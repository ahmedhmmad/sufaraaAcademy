'use client';

// زر صغير لإعادة تعيين كلمة المرور داخل صفوف الجداول (صفحة المركز وغيرها). الصلاحية يفحصها Admin API.
import { useState } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { Notice } from '@/components/ui';
import { adminApi } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function ResetPasswordButton({ userId, login }: { userId: string; login: string }) {
  const reset = useAction();
  const [creds, setCreds] = useState<string | null>(null);
  if (creds) return <CredentialsBox title="كلمة مرور مؤقتة جديدة" login={login} password={creds} onClose={() => setCreds(null)} />;
  return (
    <span className="inline-flex flex-col gap-1">
      <button
        type="button"
        className="inline-flex h-8 items-center rounded-lg border border-navy/30 px-3 text-xs font-bold text-navy hover:bg-navy-50 disabled:opacity-50"
        disabled={reset.busy || !reset.ready}
        onClick={() => reset.run(() => adminApi<{ temporary_password: string }>(`/users/${userId}/reset-password`, {}), { onOk: (d) => setCreds(d.temporary_password) })}
      >
        {reset.busy ? 'جارٍ…' : 'كلمة مرور جديدة'}
      </button>
      {reset.error ? <Notice kind="error">{reset.error}</Notice> : null}
    </span>
  );
}
