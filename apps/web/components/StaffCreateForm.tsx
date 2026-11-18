'use client';

import { useState, type FormEvent } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { adminApi } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

type StaffRole = 'teacher' | 'center_supervisor' | 'staff';
const ROLE_LABEL: Record<StaffRole, string> = { teacher: 'معلم', center_supervisor: 'مشرف مركز', staff: 'موظف' };

export function StaffCreateForm({
  centers,
  roles,
  allowNoCenter = false,
  defaultCenterId,
}: {
  centers: { id: string; name: string }[];
  roles: StaffRole[];
  allowNoCenter?: boolean;
  defaultCenterId?: string;
}) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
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
          ...(String(f.get('center_id') ?? '') ? { center_id: String(f.get('center_id')), membership_role: String(f.get('role')) } : {}),
          ...(useEmail ? { email: identifier } : { username: identifier }),
          ...(gender ? { gender } : {}),
        }),
      {
        onOk: (data) => {
          setCreds({ login: identifier, password: data.temporary_password });
          form.reset();
        },
      },
    );
  }

  if (creds) {
    return <CredentialsBox title="أُنشئ حساب الطاقم" login={creds.login} password={creds.password} onClose={() => setCreds(null)} />;
  }
  if (!open) {
    return (
      <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
        إضافة عضو طاقم
      </button>
    );
  }

  return (
    <Card title="حساب طاقم جديد" className="w-full">
      <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
        <Field label="الاسم الكامل" htmlFor="s-name">
          <input id="s-name" name="full_name" required minLength={2} maxLength={120} className={inputCls} />
        </Field>
        <Field label="المركز" htmlFor="s-center">
          <select id="s-center" name="center_id" required={!allowNoCenter} defaultValue={defaultCenterId ?? ''} className={inputCls}>
            <option value="" disabled={!allowNoCenter}>
              {allowNoCenter ? 'بلا مركز الآن (تُمنح الصلاحيات لاحقاً)' : 'اختر المركز'}
            </option>
            {centers.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="الدور في المركز" htmlFor="s-role">
          <select id="s-role" name="role" required className={inputCls}>
            {roles.map((r) => (
              <option key={r} value={r}>
                {ROLE_LABEL[r]}
              </option>
            ))}
          </select>
        </Field>
        <Field label="الجنس" htmlFor="s-gender">
          <select id="s-gender" name="gender" className={inputCls} defaultValue="">
            <option value="">غير محدد</option>
            <option value="m">ذكر</option>
            <option value="f">أنثى</option>
          </select>
        </Field>
        <div className="sm:col-span-2">
          <fieldset className="mb-1 flex gap-4 text-sm">
            <legend className="sr-only">طريقة الدخول</legend>
            <label className="flex items-center gap-1.5">
              <input type="radio" checked={!useEmail} onChange={() => setUseEmail(false)} /> اسم مستخدم
            </label>
            <label className="flex items-center gap-1.5">
              <input type="radio" checked={useEmail} onChange={() => setUseEmail(true)} /> بريد إلكتروني (للدخول فقط، لا يُرسل إليه شيء)
            </label>
          </fieldset>
          <Field
            label={useEmail ? 'البريد' : 'اسم المستخدم'}
            htmlFor="s-id"
            hint={useEmail ? undefined : 'حروف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية، من 4 إلى 30 (مثل teacher.ahmad)'}
          >
            <input
              id="s-id"
              name="identifier"
              required
              dir="ltr"
              type={useEmail ? 'email' : 'text'}
              pattern={useEmail ? undefined : '[a-z0-9._]{4,30}'}
              autoCapitalize="none"
              className={`${inputCls} text-left`}
            />
          </Field>
        </div>
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء الحساب'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إغلاق
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
