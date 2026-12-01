'use client';

import Link from 'next/link';
import { useState, type FormEvent } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { adminApi, saveNationalId } from '@/lib/client-api';
import { nationalIdToUsername } from '@/lib/identity';
import { useAction } from '@/lib/use-action';

export function StudentCreateForm({ centers, defaultCenterId }: { centers: { id: string; name: string }[]; defaultCenterId?: string }) {
  const { busy, error, ready, run, setError } = useAction();
  const [open, setOpen] = useState(false);
  const [creds, setCreds] = useState<{ login: string; password: string; studentId?: string } | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const f = new FormData(form);
    // D238: التسجيل الجديد برقم الهوية وحده، وهو اسم الدخول
    const nationalId = String(f.get('national_id') ?? '').trim();
    const username = nationalIdToUsername(nationalId);
    if (!username) return setError('رقم الهوية غير صالح: أرقام وحروف لاتينية فقط (4 إلى 30 خانة)');
    const gender = String(f.get('gender') ?? '');
    const birth = String(f.get('birth') ?? '');
    await run(
      async () => {
        const made = await adminApi<{ temporary_password: string; student_id?: string }>('/users', {
          kind: 'student',
          full_name: String(f.get('full_name')),
          center_id: String(f.get('center_id')),
          username,
          ...(gender ? { gender } : {}),
          ...(birth ? { birth_date: birth } : {}),
        });
        if (!made.ok || !made.data.student_id) return made;
        // الهوية تُشفَّر في الخادم؛ فشل حفظها لا يلغي الحساب (يكملها من ملف الطالب)
        const nid = await saveNationalId(made.data.student_id, nationalId);
        if (!nid.ok) return { ok: false as const, code: nid.code, message: `أُنشئ الحساب (${username}) لكن تعذّر حفظ رقم الهوية: ${nid.message}` };
        return made;
      },
      {
        onOk: (d) => {
          setCreds({ login: username, password: d.temporary_password, studentId: d.student_id });
          form.reset();
        },
      },
    );
  }

  if (creds) {
    return (
      <div className="w-full space-y-2">
        <CredentialsBox title="أُنشئ حساب الطالب" login={creds.login} password={creds.password} onClose={() => setCreds(null)} />
        {creds.studentId ? (
          <Link href={`/students/${creds.studentId}`} className="text-sm text-navy underline-offset-2 hover:underline">
            فتح صفحة الطالب لتسجيله في حلقة وربط ولي أمره
          </Link>
        ) : null}
      </div>
    );
  }
  if (!open) {
    return (
      <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
        إضافة طالب
      </button>
    );
  }
  return (
    <Card title="طالب جديد" className="w-full">
      <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
        <Field label="الاسم الكامل" htmlFor="st-name">
          <input id="st-name" name="full_name" required minLength={2} maxLength={120} className={inputCls} />
        </Field>
        <Field label="المركز" htmlFor="st-center">
          <select id="st-center" name="center_id" required defaultValue={defaultCenterId ?? ''} className={inputCls}>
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
        <Field label="رقم الهوية" htmlFor="st-nid" hint="هو اسم دخول الطالب">
          <input id="st-nid" name="national_id" required dir="ltr" maxLength={30} autoComplete="off" className={`${inputCls} text-left`} />
        </Field>
        <Field label="الجنس" htmlFor="st-gender" hint="يُستخدم للتحقق من ملاءمة الحلقات المخصصة">
          <select id="st-gender" name="gender" defaultValue="" className={inputCls}>
            <option value="">غير محدد</option>
            <option value="m">ذكر</option>
            <option value="f">أنثى</option>
          </select>
        </Field>
        <Field label="تاريخ الميلاد" htmlFor="st-birth">
          <input id="st-birth" name="birth" type="date" className={inputCls} />
        </Field>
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
