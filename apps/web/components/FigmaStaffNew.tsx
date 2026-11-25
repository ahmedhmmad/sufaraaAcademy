'use client';

// إضافة معلم أو موظف بتصميم Figma (src/app/(frontend)/staff/StaffForm.tsx في مشروع التصميم).
// الإنشاء: حساب الدخول عبر Admin API، ثم تُحفظ البيانات المهنية والقرآنية عبر set_staff_details.
// «صلاحية الدخول في المركز» منفصلة عن «الأدوار الوظيفية»: الأولى تمنح الصلاحيات، والثانية وصف للعمل فقط.
import Link from 'next/link';
import { useState, type FormEvent, type ReactNode } from 'react';
import { AcademyIcon } from '@/components/AcademyIcon';
import { CredentialsBox } from '@/components/CredentialsBox';
import { adminApi, rpc, saveNationalId } from '@/lib/client-api';
import { normalizePhone, PHONE_HINT } from '@/lib/phone';
import { useAction } from '@/lib/use-action';
import { fillUsernameFromId } from '@/lib/identity';

export const JOB_ROLES: [string, string][] = [
  ['memorizer', 'محفّظ'],
  ['teacher', 'معلم رئيسي'],
  ['assistant', 'معلم مساعد'],
  ['supervisor', 'مشرف'],
  ['administrator', 'إداري'],
  ['employee', 'موظف'],
];

export const ACCESS_ROLES: [string, string][] = [
  ['teacher', 'معلم (حلقاته فقط)'],
  ['staff', 'موظف إداري'],
];

const field = 'w-full rounded-xl border border-[#d6dbe5] bg-white px-3 py-2.5 text-xs text-ink focus:border-gold focus:outline-none';

function Section({ icon, tone, title, description, children }: { icon: 'identity' | 'teacher' | 'book'; tone: string; title: string; description: string; children: ReactNode }) {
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

function parseLines(text: string): [string, string | null][] {
  return text
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean)
    .map((l) => {
      const [a, b] = l.split('|').map((x) => x.trim());
      return [a ?? '', b || null];
    });
}

export function FigmaStaffNew({ centers, allowNoCenter = false }: { centers: { id: string; name: string }[]; allowNoCenter?: boolean }) {
  const { busy, error, ready, run } = useAction();
  const [created, setCreated] = useState<{ login: string; password: string; userId: string } | null>(null);
  const [localError, setLocalError] = useState<string | null>(null);
  const [useEmail, setUseEmail] = useState(false);

  function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setLocalError(null);
    const form = e.currentTarget;
    const f = new FormData(form);
    const v = (k: string) => String(f.get(k) ?? '').trim();
    const identifier = v('identifier');
    const jobRoles = f.getAll('job_roles').map(String);
    const memorized = v('quran_memorized_parts');
    const mastered = v('quran_mastered_parts');
    const pass = { value: '' };
    void run(
      async () => {
        const phone = normalizePhone(v('phone'));
        if (!phone.ok) return { ok: false as const, code: 'validation_failed', message: `رقم الجوال غير صالح: ${PHONE_HINT}` };
        const whatsapp = normalizePhone(v('whatsapp'));
        if (!whatsapp.ok) return { ok: false as const, code: 'validation_failed', message: `رقم الواتساب غير صالح: ${PHONE_HINT}` };
        const made = await adminApi<{ user_id: string; temporary_password: string }>('/users', {
          kind: 'staff',
          full_name: v('full_name'),
          // بلا مركز (D123): حساب طاقم بلا عضوية ولا منصب، تُمنح له الصلاحيات بعد ذلك من صفحته
          ...(v('center_id') ? { center_id: v('center_id'), membership_role: v('access_role') } : {}),
          ...(useEmail ? { email: identifier } : { username: identifier }),
          ...(v('gender') ? { gender: v('gender') } : {}),
        });
        if (!made.ok) return made;
        pass.value = made.data.temporary_password;
        const details = await rpc('set_staff_details', {
          p_user: made.data.user_id,
          p_full_name: v('full_name'),
          p_phone: phone.value,
          p_birth_date: v('birth_date') || null,
          p_marital_status: v('marital_status') || null,
          p_residence: v('residence') || null,
          p_qualification: v('qualification') || null,
          p_whatsapp: whatsapp.value,
          p_specialization: v('specialization') || null,
          p_work_start: v('work_start') || null,
          p_work_end: v('work_end') || null,
          p_annual_leave_days: v('annual_leave_days') ? Number(v('annual_leave_days')) : null,
          p_used_leave_days: v('used_leave_days') ? Number(v('used_leave_days')) : null,
          p_quran_memorized_parts: memorized ? Number(memorized) : null,
          p_quran_mastered_parts: mastered ? Number(mastered) : null,
          p_full_quran_mastered: f.get('full_quran_mastered') === 'on',
          p_quran_level_notes: v('quran_level_notes') || null,
          p_quran_level_updated_at: v('quran_level_updated_at') || null,
          p_tajweed_courses: parseLines(v('tajweed_courses')).map(([courseName, issuer]) => ({ courseName, issuer })),
          p_quran_ijazat: parseLines(v('quran_ijazat')).map(([title, sanad]) => ({ title, sanad })),
          p_job_roles: jobRoles,
        });
        if (!details.ok) return details;
        // رقم الهوية يُشفَّر في خادم التطبيق (D82)، لا يمر بـ RPC
        if (v('national_id')) {
          const nid = await saveNationalId(made.data.user_id, v('national_id'));
          if (!nid.ok) return nid;
        }
        return { ok: true as const, data: { userId: made.data.user_id } };
      },
      {
        refresh: false,
        onOk: (d) => {
          if (d && 'userId' in d) setCreated({ login: identifier, password: pass.value, userId: d.userId });
          form.reset();
        },
      },
    );
  }

  if (created)
    return (
      <div className="card space-y-4">
        <CredentialsBox title="أُنشئ حساب الطاقم" login={created.login} password={created.password} onClose={() => setCreated(null)} />
        <Link className="gold-button inline-flex" href={`/staff/${created.userId}`}>
          فتح ملف العضو
        </Link>
      </div>
    );

  return (
    <form onSubmit={onSubmit} className="space-y-4" noValidate>
      <Section icon="identity" tone="bg-navy-50 text-navy" title="البيانات الأساسية" description="بيانات التعريف والتواصل">
        <div className="grid gap-4 md:grid-cols-2">
          <L title="الاسم الكامل" wide>
            <input className={field} name="full_name" required minLength={2} maxLength={120} />
          </L>
          <L title="اسم الدخول" hint="أحرف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية (4 إلى 30)">
            <input className={field} name="identifier" required dir="ltr" pattern={useEmail ? undefined : '[a-z0-9._]{4,30}'} type={useEmail ? 'email' : 'text'} autoCapitalize="none" />
            <span className="mt-2 flex gap-3 text-[10px]">
              <label className="flex items-center gap-1.5">
                <input type="radio" checked={!useEmail} onChange={() => setUseEmail(false)} /> اسم مستخدم
              </label>
              <label className="flex items-center gap-1.5">
                <input type="radio" checked={useEmail} onChange={() => setUseEmail(true)} /> بريد إلكتروني
              </label>
            </span>
          </L>
          <L title="رقم الجوال" hint="بصيغة دولية مثل +970599000000">
            <input className={field} name="phone" dir="ltr" />
          </L>
          <L title="رقم الواتساب">
            <input className={field} name="whatsapp" dir="ltr" />
          </L>
          <L title="رقم الهوية">
            <input className={field} name="national_id" dir="ltr" maxLength={30} onInput={(e) => { if (!useEmail) fillUsernameFromId(e.currentTarget, 'identifier'); }} />
          </L>
          <L title="تاريخ الميلاد">
            <input className={field} name="birth_date" type="date" />
          </L>
          <L title="الجنس">
            <select className={field} name="gender" defaultValue="">
              <option value="">غير محدد</option>
              <option value="m">ذكر</option>
              <option value="f">أنثى</option>
            </select>
          </L>
          <L title="الحالة الاجتماعية">
            <select className={field} name="marital_status" defaultValue="">
              <option value="">غير محددة</option>
              <option value="single">أعزب</option>
              <option value="married">متزوج</option>
              <option value="other">أخرى</option>
            </select>
          </L>
          <L title="المدينة الحالية">
            <input className={field} name="residence" />
          </L>
        </div>
      </Section>

      <Section icon="teacher" tone="bg-navy-50 text-navy" title="الارتباط الوظيفي" description="المركز وصلاحية الدخول فيه، والأدوار الوظيفية، والمؤهل وأوقات الدوام">
        <div className="grid gap-4 md:grid-cols-2">
          <L title="المركز">
            <select className={field} name="center_id" required={!allowNoCenter} defaultValue="">
              <option value="" disabled={!allowNoCenter}>
                {allowNoCenter ? 'بلا مركز الآن (تُمنح الصلاحيات لاحقاً)' : 'اختر المركز'}
              </option>
              {centers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </L>
          <L title="صلاحية الدخول في المركز" hint={allowNoCenter ? 'تُتجاهل إن لم يُختر مركز؛ وتُمنح المناصب العامة (مدير، سكرتير…) من صفحة الموظف بعد إنشائه' : 'هذه هي التي تمنح الصلاحيات في النظام'}>
            <select className={field} name="access_role" required defaultValue="teacher">
              {ACCESS_ROLES.map(([value, label]) => (
                <option key={value} value={value}>
                  {label}
                </option>
              ))}
            </select>
          </L>
          <div className="md:col-span-2">
            <span className="mb-2 block text-[10px] font-bold">الأدوار الوظيفية</span>
            <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
              {JOB_ROLES.map(([value, label]) => (
                <label className="flex min-h-11 items-center gap-2 rounded-xl border border-[#e6e9f0] bg-[#f9fafc] px-3 text-[10px]" key={value}>
                  <input type="checkbox" name="job_roles" value={value} /> {label}
                </label>
              ))}
            </div>
          </div>
          <L title="المؤهل العلمي">
            <input className={field} name="qualification" />
          </L>
          <L title="التخصص">
            <input className={field} name="specialization" />
          </L>
          <L title="بداية الدوام">
            <input className={field} name="work_start" type="time" />
          </L>
          <L title="نهاية الدوام">
            <input className={field} name="work_end" type="time" />
          </L>
        </div>
      </Section>

      <Section icon="book" tone="bg-[#e8f5ef] text-[#047857]" title="المستوى القرآني" description="الأجزاء المحفوظة والمثبتة، والدورات والإجازات">
        <div className="grid gap-4 md:grid-cols-3">
          <L title="الأجزاء المحفوظة" hint="من 0 إلى 30">
            <input className={field} name="quran_memorized_parts" type="number" min={0} max={30} />
          </L>
          <L title="الأجزاء المثبتة" hint="من 0 إلى 30">
            <input className={field} name="quran_mastered_parts" type="number" min={0} max={30} />
          </L>
          <L title="آخر تحديث للمستوى">
            <input className={field} name="quran_level_updated_at" type="date" />
          </L>
          <L title="الإجازة في القرآن كاملاً" hint="مثبت للقرآن الكريم كاملاً">
            <label className="flex min-h-11 items-center gap-2 rounded-xl border border-[#e6e9f0] bg-[#f9fafc] px-3 text-[10px] font-bold">
              <input type="checkbox" name="full_quran_mastered" /> نعم
            </label>
          </L>
          <L title="الإجازة في الأحكام والتجويد" hint="سطر لكل دورة: اسم الدورة | الجهة المانحة">
            <textarea className={`${field} min-h-24`} name="tajweed_courses" placeholder={'دورة التجويد | الجهة المانحة'} />
          </L>
          <L title="الإجازات القرآنية والسند والقراءات" hint="سطر لكل إجازة: الإجازة | السند">
            <textarea className={`${field} min-h-24`} name="quran_ijazat" placeholder={'رواية حفص عن عاصم | وصف السند'} />
          </L>
          <L title="ملاحظات توثيق المستوى" wide>
            <textarea className={`${field} min-h-24`} name="quran_level_notes" />
          </L>
        </div>
      </Section>

      <Section icon="identity" tone="bg-[#fff6e6] text-[#b45309]" title="الإجازات" description="رصيد الإجازة السنوية والمستخدم منها">
        <div className="grid gap-4 md:grid-cols-2">
          <L title="الإجازات المستحقة (أيام)">
            <input className={field} name="annual_leave_days" type="number" min={0} max={366} />
          </L>
          <L title="الإجازات المستخدمة (أيام)">
            <input className={field} name="used_leave_days" type="number" min={0} max={366} />
          </L>
        </div>
      </Section>

      {localError || error ? <p role="alert" className="rounded-xl border border-[#efb9b9] bg-[#fff0f0] p-4 text-[11px] font-bold text-[#b91c1c]">{localError ?? error}</p> : null}

      <div className="sticky bottom-3 flex flex-col-reverse gap-2 rounded-2xl border border-[rgba(15,35,82,.08)] bg-white/95 p-3 shadow-[0_8px_28px_rgba(15,35,82,.12)] backdrop-blur sm:flex-row sm:justify-end">
        <Link className="secondary-button" href="/staff">
          إلغاء
        </Link>
        <button type="submit" className="gold-button" disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ وإضافة العضو'}
        </button>
      </div>
    </form>
  );
}
