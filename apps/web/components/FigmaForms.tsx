'use client';

// نماذج الطالب والعضو بتصميم Figma (D73): إضافة وتعديل، بالحقول التي يدعمها الخادم والقاعدة.
import { useState, type FormEvent, type ReactNode } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { adminApi, rpc, saveNationalIdChange } from '@/lib/client-api';
import { normalizePhone, PHONE_HINT } from '@/lib/phone';
import { pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';

const input = 'h-10 w-full rounded-xl border border-[#d6dbe5] bg-white px-3 text-xs text-ink focus:border-gold focus:outline-none';
const label = 'mb-1.5 block text-[11px] font-bold text-navy';

function Field({ title, hint, children, wide = false }: { title: string; hint?: string; children: ReactNode; wide?: boolean }) {
  return (
    <label className={`block ${wide ? 'md:col-span-2' : ''}`}>
      <span className={label}>{title}</span>
      {children}
      {hint ? <span className="mt-1 block text-[10px] text-ink-muted">{hint}</span> : null}
    </label>
  );
}

/** إضافة طالب: حساب باسم دخول وكلمة مؤقتة تُسلَّم يدوياً (كما في النظام). */

export function FigmaStudentCreate({ centers, defaultCenterId }: { centers: { id: string; name: string }[]; defaultCenterId?: string }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [creds, setCreds] = useState<{ login: string; password: string; studentId?: string } | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const f = new FormData(form);
    const username = String(f.get('username')).trim();
    const gender = String(f.get('gender') ?? '');
    const birth = String(f.get('birth') ?? '');
    await run(
      () =>
        adminApi<{ temporary_password: string; student_id?: string }>('/users', {
          kind: 'student',
          full_name: String(f.get('full_name')),
          center_id: String(f.get('center_id')),
          username,
          ...(gender ? { gender } : {}),
          ...(birth ? { birth_date: birth } : {}),
        }),
      {
        onOk: (d) => {
          setCreds({ login: username, password: d.temporary_password, studentId: d.student_id });
          form.reset();
          setOpen(false);
        },
      },
    );
  }

  if (creds)
    return (
      <div className="w-full space-y-2">
        <CredentialsBox title="أُنشئ حساب الطالب" login={creds.login} password={creds.password} onClose={() => setCreds(null)} />
      </div>
    );
  if (!open)
    return (
      <button type="button" className="gold-button" onClick={() => setOpen(true)}>
        إضافة طالب
      </button>
    );
  return (
    <div className="card w-full">
      <form onSubmit={onSubmit} className="space-y-4" noValidate>
        <h2 className="m-0 text-base font-extrabold text-navy">إضافة طالب جديد</h2>
        <div className="grid gap-3 md:grid-cols-2">
          <Field title="الاسم رباعياً" wide>
            <input name="full_name" required minLength={2} maxLength={120} className={input} />
          </Field>
          <Field title="اسم الدخول" hint="أحرف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية (4 إلى 30)">
            <input name="username" required dir="ltr" className={input} />
          </Field>
          <Field title="المركز">
            <select name="center_id" required defaultValue={defaultCenterId ?? ''} className={input}>
              <option value="" disabled>
                اختر المركز
              </option>
              {centers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </Field>
          <Field title="الجنس">
            <select name="gender" defaultValue="" className={input}>
              <option value="">غير محدد</option>
              <option value="m">طلاب</option>
              <option value="f">طالبات</option>
            </select>
          </Field>
          <Field title="تاريخ الميلاد">
            <input name="birth" type="date" className={input} />
          </Field>
        </div>
        {error ? <p role="alert" className="rounded-xl border border-[#fecaca] bg-[#fef2f2] px-3 py-2 text-xs text-[#b91c1c]">{error}</p> : null}
        <div className="flex flex-wrap gap-2">
          <button type="submit" className="gold-button" disabled={busy || !ready}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء الحساب'}
          </button>
          <button type="button" className="secondary-button" onClick={() => setOpen(false)}>
            إلغاء
          </button>
        </div>
      </form>
    </div>
  );
}

export const CURRICULUM_OPTIONS: [string, string][] = [
  ['reading_arabic', 'قراءة عربية'],
  ['tajweed_improvement', 'تحسين تلاوة'],
  ['memorization', 'حفظ'],
  ['consolidation', 'تثبيت'],
];
export const AHKAM_OPTIONS: [string, string][] = [
  ['arabic_reading', 'قراءة عربية'],
  ['qualifying', 'تأهيلية'],
  ['advanced', 'عليا'],
  ['sanad_qualification', 'تأهيل سند'],
  ['sanad', 'سند'],
  ['qiraat', 'قراءات'],
];

export interface StudentEditValues {
  full_name: string;
  gender: string;
  birth_date: string | null;
  national_id: string | null;
  whatsapp: string | null;
  pii: boolean;
  curriculum: string | null;
  delivery_mode: string | null;
  memorized_juz: number | null;
  plan_quarters: number | null;
  plan_month: string | null;
  ahkam_courses: string[];
}

/** تعديل بيانات الطالب الإضافية (الاسم والهوية والمنهج والخطة والدورات). */
export function FigmaStudentEdit({ studentId, values, canManage }: { studentId: string; values: StudentEditValues; canManage: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  const [editing, setEditing] = useState(false);
  const [localError, setLocalError] = useState<string | null>(null);
  const planPages = values.plan_quarters != null ? String(values.plan_quarters / 4) : '';

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setLocalError(null);
    const f = new FormData(e.currentTarget);
    const raw = String(f.get('plan_pages') ?? '').trim();
    const q = raw ? pagesToQuarters(raw) : null;
    if (raw && q === null) return setLocalError('عدد صفحات الخطة رقم موجب، الكسور مقبولة (مثل 10 أو 12.5)');
    const month = String(f.get('plan_month') ?? '');
    const juz = String(f.get('memorized_juz') ?? '').trim();
    const waN = normalizePhone(String(f.get('whatsapp') ?? ''));
    if (!waN.ok) return setLocalError(`رقم الواتساب غير صالح: ${PHONE_HINT}`);
    await run(
      async () => {
        const saved = await rpc('set_student_details', {
          p_student: studentId,
          p_full_name: String(f.get('full_name')),
          p_birth_date: String(f.get('birth_date') ?? '') || null,
          p_gender: String(f.get('gender')),
          p_curriculum: String(f.get('curriculum') ?? ''),
          p_delivery_mode: String(f.get('delivery_mode') ?? ''),
          p_memorized_juz: juz ? Number(juz) : null,
          p_whatsapp: values.pii || waN.value ? (waN.value ?? '') : null,
          p_plan_quarters: q,
          p_plan_month: month ? `${month}-01` : null,
          p_ahkam: f.getAll('ahkam').map(String),
        });
        if (!saved.ok) return saved;
        const nid = await saveNationalIdChange(studentId, String(f.get('national_id') ?? ''), values.pii, values.national_id);
        if (nid && !nid.ok) return nid;
        return saved;
      },
      { success: 'حُفظت البيانات', onOk: () => setEditing(false) },
    );
  }

  if (!editing)
    return (
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="text-xs text-ink-muted">{done ?? 'الاسم والهوية والمنهج والخطة والدورات. التعديل من هذا النموذج فقط.'}</p>
        {canManage ? (
          <button type="button" className="gold-button" onClick={() => setEditing(true)} disabled={!ready}>
            تعديل البيانات
          </button>
        ) : null}
      </div>
    );

  return (
    <form onSubmit={onSubmit} className="space-y-4" noValidate>
      <div className="grid gap-3 md:grid-cols-2">
        <Field title="الاسم رباعياً" wide>
          <input name="full_name" defaultValue={values.full_name} required minLength={2} maxLength={120} className={input} />
        </Field>
        <Field title="تاريخ الميلاد">
          <input name="birth_date" type="date" defaultValue={values.birth_date ?? ''} className={input} />
        </Field>
        <Field title="النوع">
          <select name="gender" defaultValue={values.gender} className={input}>
            <option value="m">طلاب</option>
            <option value="f">طالبات</option>
          </select>
        </Field>
        <Field title="رقم الهوية" hint={values.pii ? undefined : 'مقنّع: لا تملك صلاحية الاطلاع الكامل'}>
          <input name="national_id" defaultValue={values.national_id ?? ''} dir="ltr" disabled={!values.pii && values.national_id !== null} className={input} />
        </Field>
        <Field title="رقم الواتساب" hint="بصيغة دولية مثل +970599000000">
          <input name="whatsapp" defaultValue={values.whatsapp ?? ''} dir="ltr" disabled={!values.pii && values.whatsapp !== null} className={input} />
        </Field>
        <Field title="المنهج">
          <select name="curriculum" defaultValue={values.curriculum ?? ''} className={input}>
            <option value="">لم يُحدد</option>
            {CURRICULUM_OPTIONS.map(([v, t]) => (
              <option key={v} value={v}>
                {t}
              </option>
            ))}
          </select>
        </Field>
        <Field title="طريقة الشرح">
          <select name="delivery_mode" defaultValue={values.delivery_mode ?? ''} className={input}>
            <option value="">لم تُحدد</option>
            <option value="in_person">وجاهي</option>
            <option value="online">إلكتروني</option>
          </select>
        </Field>
        <Field title="الأجزاء المحفوظة" hint="من 0 إلى 30">
          <input name="memorized_juz" type="number" min={0} max={30} defaultValue={values.memorized_juz ?? ''} className={input} />
        </Field>
        <Field title="خطة الشهر (صفحات)" hint="كسور مقبولة، مثل 10 أو 12.5">
          <input name="plan_pages" defaultValue={planPages} dir="ltr" className={input} />
        </Field>
        <Field title="شهر الخطة">
          <input name="plan_month" type="month" defaultValue={values.plan_month ? values.plan_month.slice(0, 7) : ''} className={input} />
        </Field>
        <fieldset className="md:col-span-2">
          <legend className={label}>دورات الأحكام والشهادات</legend>
          <div className="grid gap-2 sm:grid-cols-3">
            {AHKAM_OPTIONS.map(([v, t]) => (
              <label key={v} className="flex items-center gap-2 rounded-xl border border-[#e6e9f0] px-3 py-2 text-xs">
                <input type="checkbox" name="ahkam" value={v} defaultChecked={values.ahkam_courses.includes(v)} />
                {t}
              </label>
            ))}
          </div>
        </fieldset>
      </div>
      {localError || error ? <p role="alert" className="rounded-xl border border-[#fecaca] bg-[#fef2f2] px-3 py-2 text-xs text-[#b91c1c]">{localError ?? error}</p> : null}
      <div className="flex flex-wrap gap-2">
        <button type="submit" className="gold-button" disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ البيانات'}
        </button>
        <button type="button" className="secondary-button" onClick={() => setEditing(false)}>
          إلغاء
        </button>
      </div>
    </form>
  );
}

type StaffRole = 'teacher' | 'center_supervisor' | 'staff';
const ROLE_LABEL: Record<StaffRole, string> = { teacher: 'معلم', center_supervisor: 'مشرف مركز', staff: 'موظف' };

/** إضافة عضو طاقم بتصميم Figma: المنطق نفسه (adminApi) والحقول نفسها. */
export function FigmaStaffCreate({ centers, roles, defaultCenterId, initialOpen = false }: { centers: { id: string; name: string }[]; roles: StaffRole[]; defaultCenterId?: string; initialOpen?: boolean }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(initialOpen);
  const [useEmail, setUseEmail] = useState(false);
  const [creds, setCreds] = useState<{ login: string; password: string } | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const f = new FormData(form);
    const identifier = String(f.get('identifier')).trim();
    const gender = String(f.get('gender') ?? '');
    await run(
      () =>
        adminApi<{ temporary_password: string }>('/users', {
          kind: 'staff',
          full_name: String(f.get('full_name')),
          center_id: String(f.get('center_id')),
          membership_role: String(f.get('role')),
          ...(useEmail ? { email: identifier } : { username: identifier }),
          ...(gender ? { gender } : {}),
        }),
      {
        onOk: (data) => {
          setCreds({ login: identifier, password: data.temporary_password });
          form.reset();
          setOpen(false);
        },
      },
    );
  }

  if (creds) return <CredentialsBox title="أُنشئ حساب الطاقم" login={creds.login} password={creds.password} onClose={() => setCreds(null)} />;
  if (!open)
    return (
      <button type="button" className="gold-button" onClick={() => setOpen(true)}>
        إضافة عضو طاقم
      </button>
    );
  return (
    <div className="card w-full">
      <form onSubmit={onSubmit} className="space-y-4" noValidate>
        <h2 className="m-0 text-base font-extrabold text-navy">حساب طاقم جديد</h2>
        <div className="grid gap-3 md:grid-cols-2">
          <Field title="الاسم الكامل" wide>
            <input name="full_name" required minLength={2} maxLength={120} className={input} />
          </Field>
          <Field title="المركز">
            <select name="center_id" required defaultValue={defaultCenterId ?? ''} className={input}>
              <option value="" disabled>
                اختر المركز
              </option>
              {centers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </Field>
          <Field title="الدور في المركز">
            <select name="role" required className={input}>
              {roles.map((r) => (
                <option key={r} value={r}>
                  {ROLE_LABEL[r]}
                </option>
              ))}
            </select>
          </Field>
          <Field title="الجنس">
            <select name="gender" defaultValue="" className={input}>
              <option value="">غير محدد</option>
              <option value="m">ذكر</option>
              <option value="f">أنثى</option>
            </select>
          </Field>
          <div className="md:col-span-2">
            <div className="mb-2 flex gap-4 text-xs">
              <label className="flex items-center gap-1.5">
                <input type="radio" checked={!useEmail} onChange={() => setUseEmail(false)} /> اسم مستخدم
              </label>
              <label className="flex items-center gap-1.5">
                <input type="radio" checked={useEmail} onChange={() => setUseEmail(true)} /> بريد إلكتروني (للدخول فقط)
              </label>
            </div>
            <Field title={useEmail ? 'البريد' : 'اسم المستخدم'} hint={useEmail ? undefined : 'حروف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية، من 4 إلى 30'}>
              <input name="identifier" required dir="ltr" type={useEmail ? 'email' : 'text'} pattern={useEmail ? undefined : '[a-z0-9._]{4,30}'} autoCapitalize="none" className={input} />
            </Field>
          </div>
        </div>
        {error ? <p role="alert" className="rounded-xl border border-[#fecaca] bg-[#fef2f2] px-3 py-2 text-xs text-[#b91c1c]">{error}</p> : null}
        <div className="flex flex-wrap gap-2">
          <button type="submit" className="gold-button" disabled={busy || !ready}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء الحساب'}
          </button>
          <button type="button" className="secondary-button" onClick={() => setOpen(false)}>
            إلغاء
          </button>
        </div>
      </form>
    </div>
  );
}
