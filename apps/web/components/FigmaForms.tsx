'use client';

// نماذج الطالب والعضو بتصميم Figma (D73): الإضافة (تعديل الطالب في الشاشة الموحَّدة، D173/D175)، بالحقول التي يدعمها الخادم والقاعدة.
import { useState, type FormEvent, type ReactNode } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { adminApi } from '@/lib/client-api';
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
              <option value="m">ذكر</option>
              <option value="f">أنثى</option>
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
