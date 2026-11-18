'use client';

// صفحة «إضافة طالب» بتصميم Figma (D76): أقسام (شخصية، تعليمية، ارتباط، خطة) وشريط حفظ ثابت أسفل الصفحة.
// الإنشاء يمر بمسار الحساب الحالي (Admin API)، ثم تُحفظ البيانات الإضافية وتُسجَّل الحلقة عبر الدوال نفسها.
import Link from 'next/link';
import { useMemo, useState, type FormEvent, type ReactNode } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { AcademyIcon } from '@/components/AcademyIcon';
import { adminApi, rpc, saveNationalId } from '@/lib/client-api';
import { normalizePhone, PHONE_HINT } from '@/lib/phone';
import { pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';

const CURRICULUM: [string, string][] = [
  ['reading_arabic', 'قراءة عربية'],
  ['tajweed_improvement', 'تحسين تلاوة'],
  ['memorization', 'حفظ'],
  ['consolidation', 'تثبيت'],
];

const field = 'w-full rounded-xl border border-[#d6dbe5] bg-white px-3 py-2.5 text-xs text-ink focus:border-gold focus:outline-none';

function Section({ icon, tone, title, description, children }: { icon: 'identity' | 'book' | 'building' | 'plan'; tone: string; title: string; description: string; children: ReactNode }) {
  return (
    <section className="card">
      <div className="flex items-start gap-3">
        <span className={`grid size-10 place-items-center rounded-xl ${tone}`}>
          <AcademyIcon name={icon} />
        </span>
        <div>
          <h2 className="text-base font-extrabold">{title}</h2>
          <p className="mt-1 text-[10px] text-ink-muted">{description}</p>
        </div>
      </div>
      <div className="mt-5">{children}</div>
    </section>
  );
}

function L({ title, hint, children, wide = false }: { title: string; hint?: string; children: ReactNode; wide?: boolean }) {
  return (
    <label className={wide ? 'md:col-span-2' : ''}>
      <span className="mb-2 block text-[10px] font-bold">{title}</span>
      {children}
      {hint ? <span className="mt-1 block text-[9px] text-ink-muted">{hint}</span> : null}
    </label>
  );
}

export function FigmaStudentNew({ centers, circles }: { centers: { id: string; name: string }[]; circles: { id: string; name: string; center: string }[] }) {
  const { busy, error, ready, run } = useAction();
  const [center, setCenter] = useState('');
  const [created, setCreated] = useState<{ login: string; password: string; studentId: string } | null>(null);
  const [localError, setLocalError] = useState<string | null>(null);
  const visibleCircles = useMemo(() => circles.filter((c) => !center || c.center === center), [center, circles]);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setLocalError(null);
    const form = e.currentTarget;
    const f = new FormData(form);
    const v = (k: string) => String(f.get(k) ?? '').trim();
    const pagesRaw = v('plan_pages');
    const quarters = pagesRaw ? pagesToQuarters(pagesRaw) : null;
    if (pagesRaw && quarters === null) return setLocalError('عدد صفحات الخطة رقم موجب، الكسور مقبولة (مثل 10 أو 12.5)');
    const juz = v('memorized_juz');
    const month = v('plan_month');
    const login = v('username');
    const password = { value: '' };
    await run(
      async () => {
        const wa = normalizePhone(v('whatsapp'));
        if (!wa.ok) return { ok: false as const, code: 'validation_failed', message: `رقم الواتساب غير صالح: ${PHONE_HINT}` };
        const made = await adminApi<{ temporary_password: string; student_id?: string }>('/users', {
          kind: 'student',
          full_name: v('full_name'),
          center_id: v('center_id'),
          username: login,
          gender: v('gender'),
          ...(v('birth_date') ? { birth_date: v('birth_date') } : {}),
        });
        if (!made.ok) return made;
        const studentId = made.data.student_id;
        password.value = made.data.temporary_password;
        if (!studentId) return { ok: true as const, data: null };
        const details = await rpc('set_student_details', {
          p_student: studentId,
          p_full_name: v('full_name'),
          p_birth_date: v('birth_date') || null,
          p_gender: v('gender'),
          p_curriculum: v('curriculum') || null,
          p_delivery_mode: v('delivery_mode') || null,
          p_memorized_juz: juz ? Number(juz) : null,
          p_whatsapp: wa.value,
          p_plan_quarters: quarters,
          p_plan_month: month ? `${month}-01` : null,
          p_ahkam: [],
        });
        if (!details.ok) return details;
        // رقم الهوية يُشفَّر في خادم التطبيق (D82)
        if (v('national_id')) {
          const nid = await saveNationalId(studentId, v('national_id'));
          if (!nid.ok) return nid;
        }
        const circle = v('circle_id');
        if (circle) {
          const en = await rpc('enroll_student', { p_student: studentId, p_circle: circle, p_client_op_id: crypto.randomUUID() });
          if (!en.ok) return en;
        }
        return { ok: true as const, data: { studentId } };
      },
      {
        refresh: false,
        onOk: (d) => {
          if (d && 'studentId' in d) setCreated({ login, password: password.value, studentId: d.studentId });
          form.reset();
        },
      },
    );
  }

  if (created)
    return (
      <div className="card space-y-4">
        <CredentialsBox title="أُنشئ حساب الطالب" login={created.login} password={created.password} onClose={() => setCreated(null)} />
        <Link className="gold-button inline-flex" href={`/students/${created.studentId}`}>
          فتح ملف الطالب
        </Link>
      </div>
    );

  return (
    <form onSubmit={onSubmit} className="space-y-4" noValidate>
      <Section icon="identity" tone="bg-navy-50 text-navy" title="البيانات الشخصية" description="هوية الطالب وبيانات التواصل">
        <div className="grid gap-4 md:grid-cols-2">
          <L title="اسم الطالب رباعياً" wide>
            <input className={field} name="full_name" required minLength={2} maxLength={120} />
          </L>
          <L title="اسم الدخول (رقم الطالب)" hint="أحرف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية (4 إلى 30)">
            <input className={field} name="username" required dir="ltr" pattern="[a-z0-9._]{4,30}" autoCapitalize="none" />
          </L>
          <L title="رقم الهوية">
            <input className={field} name="national_id" dir="ltr" maxLength={30} />
          </L>
          <L title="تاريخ الميلاد">
            <input className={field} name="birth_date" type="date" />
          </L>
          <L title="النوع">
            <select className={field} name="gender" defaultValue="m">
              <option value="m">طلاب</option>
              <option value="f">طالبات</option>
            </select>
          </L>
          <L title="رقم الواتساب" hint="بصيغة دولية مثل +970599000000">
            <input className={field} name="whatsapp" dir="ltr" />
          </L>
        </div>
      </Section>

      <Section icon="book" tone="bg-[#e8f5ef] text-[#047857]" title="البيانات التعليمية" description="المنهج وطريقة التعلم ومستوى الحفظ">
        <div className="grid gap-4 md:grid-cols-3">
          <L title="المنهج">
            <select className={field} name="curriculum" defaultValue="">
              <option value="">لم يُحدد</option>
              {CURRICULUM.map(([v, t]) => (
                <option key={v} value={v}>
                  {t}
                </option>
              ))}
            </select>
          </L>
          <L title="طريقة التعلم">
            <select className={field} name="delivery_mode" defaultValue="in_person">
              <option value="in_person">وجاهي</option>
              <option value="online">إلكتروني</option>
            </select>
          </L>
          <L title="الأجزاء المحفوظة" hint="من 0 إلى 30">
            <input className={field} name="memorized_juz" type="number" min={0} max={30} defaultValue="0" />
          </L>
        </div>
      </Section>

      <Section icon="building" tone="bg-navy-50 text-navy" title="الارتباط والتسجيل" description="المركز والحلقة التي يُسجَّل فيها الطالب">
        <div className="grid gap-4 md:grid-cols-2">
          <L title="المركز">
            <select className={field} name="center_id" required value={center} onChange={(e) => setCenter(e.target.value)}>
              <option value="">اختر المركز</option>
              {centers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </L>
          <L title="الحلقة أو الدورة" hint="اختياري: يمكن تسجيله لاحقاً من ملفه">
            <select className={field} name="circle_id" defaultValue="" disabled={!center}>
              <option value="">بدون تسجيل الآن</option>
              {visibleCircles.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </L>
        </div>
      </Section>

      <Section icon="plan" tone="bg-[#fff6e6] text-[#b45309]" title="الخطة الفردية" description="مقدار الخطة الشهرية">
        <div className="grid gap-4 md:grid-cols-2">
          <L title="خطة الشهر (صفحات)" hint="كسور مقبولة، مثل 10 أو 12.5">
            <input className={field} name="plan_pages" dir="ltr" />
          </L>
          <L title="شهر الخطة">
            <input className={field} name="plan_month" type="month" />
          </L>
        </div>
      </Section>

      {localError || error ? <p role="alert" className="rounded-xl border border-[#efb9b9] bg-[#fff0f0] p-4 text-[11px] font-bold text-[#b91c1c]">{localError ?? error}</p> : null}

      <div className="sticky bottom-3 flex flex-col-reverse gap-2 rounded-2xl border border-[rgba(15,35,82,.08)] bg-white/95 p-3 shadow-[0_8px_28px_rgba(15,35,82,.12)] backdrop-blur sm:flex-row sm:justify-end">
        <Link className="secondary-button" href="/students">
          إلغاء
        </Link>
        <button type="submit" className="gold-button" disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ وإضافة الطالب'}
        </button>
      </div>
    </form>
  );
}
