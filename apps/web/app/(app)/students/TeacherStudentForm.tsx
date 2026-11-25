'use client';

// نموذج المعلم لإضافة طالب في حلقته أو تعديله (D147، spec/60): الاسم، والبرنامج الرئيسي (من نوع الحلقة) والفرعي،
// وبيانات الحساب، ورقم الطالب ورقم ولي الأمر، وخطة الشهر بالصفحات، وحقول نموذج الطلاب (D148، spec/61).
// الإضافة: إنشاء الحساب (Admin API بحلقة المعلم) ثم التسجيل في الحلقة ثم الحفظ؛ والتعديل: الحفظ وحده.
// وفي التعديل اتجاه الحفظ ونقطة بدايته (D78) لبرامج الحفظ بالمصحف، قبل أول إتمام جزء (D153).
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState, type FormEvent, type ReactNode } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { btnPrimary, inputCls } from '@/components/ui';
import { adminApi, rpc, saveNationalIdChange } from '@/lib/client-api';
import { AHKAM, DELIVERY } from '@/lib/labels';
import { normalizePhone, PHONE_HINT } from '@/lib/phone';
import { pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';
import { fillUsernameFromId } from '@/lib/identity';

export interface TeacherFormCircle { id: string; name: string; center: string; type: 'hifz' | 'course'; programs: string[] }
export interface TeacherFormStudent {
  id: string;
  full_name: string;
  gender: string | null;
  login: string | null;
  circle: TeacherFormCircle | null;
  program: string | null;
  course_program: string | null;
  whatsapp_hint: string | null;
  guardian_hint: string | null;
  plan_pages: string;
  national_id_hint: string | null;
  birth_date: string | null;
  birth_set: boolean;
  delivery_mode: string | null;
  memorized_juz: number | null;
  ahkam_courses: string[];
  start_date: string | null;
  /** اتجاه الحفظ ونقطة البداية (D78)؛ locked بعد أول إتمام جزء */
  plan?: { start_juz: number; direction: 'asc' | 'desc'; locked: boolean };
}

function F({ label, children }: { label: string; children: ReactNode }) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-sm font-bold text-gold-700">{label}</span>
      {children}
    </label>
  );
}

export function TeacherStudentForm({
  circles,
  hifzPrograms,
  coursePrograms,
  student,
}: {
  circles: TeacherFormCircle[];
  hifzPrograms: { code: string; name: string; measure?: string }[];
  coursePrograms: { id: string; name: string }[];
  student?: TeacherFormStudent;
}) {
  const router = useRouter();
  const { busy, error, ready, run, setError } = useAction();
  const [circleId, setCircleId] = useState(student?.circle?.id ?? circles[0]?.id ?? '');
  const [created, setCreated] = useState<{ login: string; password: string; studentId: string } | null>(null);
  // حساب أُنشئ وتعذّر تسجيله أو حفظه (مثل حلقة لا تناسب جنس الطالب): الإعادة تكمل عليه ولا تنشئ حساباً ثانياً
  const [pending, setPending] = useState<{ id: string; login: string; password: string } | null>(null);
  const [birthFocus, setBirthFocus] = useState(false);
  const birthHidden = !!student?.birth_set && !student.birth_date && !birthFocus;
  const circle = student?.circle ?? circles.find((c) => c.id === circleId) ?? null;
  const [programCode, setProgramCode] = useState(student?.program ?? hifzPrograms[0]?.code ?? '');
  // برامج الحفظ بالمصحف (تحفيظ، تسميع، مراجعة، تثبيت) لا برامج الكتاب، ولا الدورات
  const showDirection = !!student?.plan && circle?.type === 'hifz' && (hifzPrograms.find((p) => p.code === programCode)?.measure ?? 'quran') !== 'book';

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const v = (k: string) => String(f.get(k) ?? '').trim();
    const wa = normalizePhone(v('whatsapp'));
    if (!wa.ok) return setError(`رقم الطالب غير صالح: ${PHONE_HINT}`);
    const gp = normalizePhone(v('guardian_phone'));
    if (!gp.ok) return setError(`رقم ولي الأمر غير صالح: ${PHONE_HINT}`);
    const planRaw = v('plan_pages');
    const planQ = planRaw ? pagesToQuarters(planRaw) : null;
    if (planRaw && (planQ === null || !Number.isInteger(planQ))) return setError('خطة الشهر عدد صفحات بمضاعفات الربع (مثل 20 أو 12.5)');
    if (!circle) return setError('اختر الحلقة');
    const program = circle.type === 'hifz' ? v('program') || null : null;
    const courseProgram = circle.type === 'course' ? v('course_program') || null : null;
    const juzRaw = v('memorized_juz');
    if (juzRaw && !/^([0-9]|[12][0-9]|30)$/.test(juzRaw)) return setError('عدد الأجزاء التي يحفظها من 0 إلى 30');
    const nidRaw = v('national_id');
    if (nidRaw && !/^[0-9A-Za-z\s\-_.]{4,30}$/.test(nidRaw)) return setError('رقم الهوية غير صالح: أرقام وحروف لاتينية فقط (4 إلى 30 خانة)');
    const birth = v('birth_date');
    const start = v('start_date');
    const save = async (id: string) => {
      const saved = await rpc('teacher_save_student', {
        p_student: id,
        p_full_name: v('full_name'),
        p_gender: v('gender'),
        p_program: program,
        p_course_program: courseProgram,
        p_whatsapp: wa.value,
        p_guardian_phone: gp.value,
        p_plan_quarters: planQ,
        p_birth_date: /^\d{4}-\d{2}-\d{2}$/.test(birth) && birth !== student?.birth_date ? birth : null,
        p_delivery_mode: v('delivery_mode') || null,
        p_memorized_juz: juzRaw ? Number(juzRaw) : null,
        p_ahkam: f.getAll('ahkam').map(String),
        p_start_date: start && start !== student?.start_date ? start : null,
      });
      if (!saved.ok) return saved;
      const nid = await saveNationalIdChange(id, nidRaw, false, student?.national_id_hint ?? null);
      if (nid && !nid.ok) return nid;
      // اتجاه الحفظ ونقطة البداية: يُرسلان إن تغيّرا وما زالا قابلين للتعديل
      const plan = student?.plan;
      if (plan && showDirection && !plan.locked) {
        const juz = Number(v('start_juz'));
        const dir = v('direction');
        if (juz !== plan.start_juz || dir !== plan.direction) {
          const set = await rpc('set_student_start_juz', { p_student: id, p_juz: juz, p_direction: dir });
          if (!set.ok) return set;
        }
      }
      return saved;
    };

    if (student) {
      await run(() => save(student.id), { refresh: false, onOk: () => router.push(`/students/${student.id}`) });
      return;
    }
    const login = v('username');
    const password = { value: '' };
    await run(
      async () => {
        let id = pending?.id;
        if (pending) password.value = pending.password;
        else {
          const made = await adminApi<{ temporary_password: string; student_id?: string }>('/users', {
            kind: 'student',
            full_name: v('full_name'),
            center_id: circle.center,
            circle_id: circle.id,
            username: login,
            gender: v('gender'),
          });
          if (!made.ok) return made;
          id = made.data.student_id;
          password.value = made.data.temporary_password;
          if (!id) return { ok: false as const, code: 'not_found', message: 'تعذّر إنشاء ملف الطالب' };
          setPending({ id, login, password: password.value });
        }
        if (!id) return { ok: false as const, code: 'not_found', message: 'تعذّر إنشاء ملف الطالب' };
        // برنامج لا تقدّمه الحلقة بعد يُضاف إليها عند الحفظ (teacher_save_student)، فالتسجيل بالافتراضي
        const en = await rpc('enroll_student', { p_student: id, p_circle: circle.id, p_client_op_id: crypto.randomUUID(), p_program: program && circle.programs.includes(program) ? program : null });
        if (!en.ok && en.code !== 'conflict') return en;
        const sv = await save(id);
        if (!sv.ok) return sv;
        return { ok: true as const, data: { studentId: id } };
      },
      { refresh: false, onOk: (d) => { setPending(null); setCreated({ login: pending?.login ?? login, password: password.value, studentId: d.studentId }); } },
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
    <form onSubmit={onSubmit} className="space-y-5 rounded-2xl border border-line bg-white p-5 shadow-card sm:p-6">
      <div className="grid gap-4 md:grid-cols-2">
        <F label="اسم الطالب :">
          <input name="full_name" required minLength={2} defaultValue={student?.full_name ?? ''} className={inputCls} />
        </F>
        <F label="الجنس :">
          <select name="gender" required defaultValue={student?.gender ?? ''} className={inputCls}>
            <option value="" disabled>اختر</option>
            <option value="m">ذكر</option>
            <option value="f">أنثى</option>
          </select>
        </F>
        {!student && circles.length > 1 ? (
          <F label="الحلقة :">
            <select value={circleId} onChange={(e) => setCircleId(e.target.value)} className={inputCls}>
              {circles.map((c) => (
                <option key={c.id} value={c.id}>{c.name}</option>
              ))}
            </select>
          </F>
        ) : null}
        <F label="البرنامج الرئيسي :">
          <input readOnly value={circle ? (circle.type === 'course' ? 'قسم الدورات' : 'قسم التحفيظ') : '—'} className={`${inputCls} bg-paper`} />
        </F>
        <F label="البرنامج الفرعي :">
          {circle?.type === 'course' ? (
            <select key="course" name="course_program" defaultValue={student?.course_program ?? ''} className={inputCls}>
              <option value="">دورة الحلقة</option>
              {coursePrograms.map((p) => (
                <option key={p.id} value={p.id}>{p.name}</option>
              ))}
            </select>
          ) : (
            <select key="hifz" name="program" value={programCode} onChange={(e) => setProgramCode(e.target.value)} className={inputCls}>
              {hifzPrograms.map((p) => (
                <option key={p.code} value={p.code}>{p.name}</option>
              ))}
            </select>
          )}
        </F>
        {student || pending ? (
          <F label="اسم الدخول :">
            <input readOnly dir="ltr" value={student?.login ?? pending?.login ?? '—'} className={`${inputCls} bg-paper`} />
          </F>
        ) : (
          <F label="اسم الدخول :">
            <input name="username" required dir="ltr" pattern="[a-z0-9._]{4,30}" className={inputCls} />
          </F>
        )}
        <F label="رقم الهوية :">
          <input name="national_id" dir="ltr" maxLength={30} autoComplete="off" onInput={(e) => fillUsernameFromId(e.currentTarget)} placeholder={student?.national_id_hint ?? ''} className={inputCls} />
        </F>
        <F label="تاريخ الميلاد :">
          <input
            name="birth_date"
            type={birthHidden ? 'text' : 'date'}
            dir="ltr"
            placeholder={birthHidden ? '••••-••-••' : ''}
            onFocus={() => setBirthFocus(true)}
            defaultValue={student?.birth_date ?? ''}
            className={inputCls}
          />
        </F>
        <F label="رقم الطالب :">
          <input name="whatsapp" dir="ltr" inputMode="tel" placeholder={student?.whatsapp_hint ?? ''} className={inputCls} />
        </F>
        <F label="رقم ولي الأمر :">
          <input name="guardian_phone" dir="ltr" inputMode="tel" placeholder={student?.guardian_hint ?? ''} className={inputCls} />
        </F>
        <F label="نظام التسميع :">
          <select name="delivery_mode" defaultValue={student?.delivery_mode ?? ''} className={inputCls}>
            {student?.delivery_mode ? null : <option value="">اختر</option>}
            {Object.entries(DELIVERY).map(([k, label]) => (
              <option key={k} value={k}>{label}</option>
            ))}
          </select>
        </F>
        <F label="عدد الأجزاء التي يحفظها :">
          <input name="memorized_juz" inputMode="numeric" defaultValue={student?.memorized_juz ?? ''} className={inputCls} />
        </F>
        <F label="تاريخ الالتحاق بالحلقة :">
          <input name="start_date" type="date" dir="ltr" defaultValue={student?.start_date ?? ''} className={inputCls} />
        </F>
        {showDirection && student?.plan ? (
          <>
            <F label="اتجاه الحفظ :">
              <select name="direction" defaultValue={student.plan.direction} disabled={student.plan.locked} className={inputCls}>
                <option value="asc">تنازلي (من سورة الفاتحة نزولاً)</option>
                <option value="desc">تصاعدي (من سورة الناس صعوداً)</option>
              </select>
            </F>
            <F label="جزء البداية :">
              <select name="start_juz" defaultValue={student.plan.start_juz} disabled={student.plan.locked} className={inputCls}>
                {Array.from({ length: 30 }, (_, i) => i + 1).map((j) => (
                  <option key={j} value={j}>الجزء {j}</option>
                ))}
              </select>
            </F>
          </>
        ) : null}
        <F label="خطة الشهر (صفحات) :">
          <input name="plan_pages" inputMode="decimal" defaultValue={student?.plan_pages ?? ''} className={inputCls} />
        </F>
      </div>
      <fieldset>
        <legend className="mb-1.5 text-sm font-bold text-gold-700">الدورات الحاصل عليها :</legend>
        <div className="flex flex-wrap gap-2">
          {Object.entries(AHKAM).map(([k, label]) => (
            <label key={k} className="inline-flex cursor-pointer items-center gap-2 rounded-full border border-line bg-white px-3 py-1.5 text-sm text-navy has-[:checked]:border-gold has-[:checked]:bg-gold-50">
              <input type="checkbox" name="ahkam" value={k} defaultChecked={student?.ahkam_courses.includes(k)} className="h-4 w-4 accent-gold" />
              {label}
            </label>
          ))}
        </div>
      </fieldset>
      {error ? <p role="alert" className="rounded-xl border border-bad-bd bg-bad-bg px-4 py-2.5 text-sm font-bold text-bad-fg">{error}</p> : null}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" disabled={busy || !ready} className={btnPrimary}>
          {busy ? 'جارٍ الحفظ…' : student ? 'حفظ' : 'إضافة الطالب'}
        </button>
        <Link href={student ? `/students/${student.id}` : '/students'} className="text-sm font-bold text-ink-muted hover:text-navy">
          إلغاء
        </Link>
      </div>
    </form>
  );
}
