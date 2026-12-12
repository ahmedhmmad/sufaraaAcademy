'use client';

import { useState, type FormEvent } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { adminApi } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** استعادة مستخدم محذوف حذفاً ناعماً (D271): تعيد حساب الدخول بكلمة مرور مؤقتة وتعيد أدواره وعضوياته وقت الحذف. */
export function RestoreUserButton({ userId, login }: { userId: string; login: string }) {
  const act = useAction();
  const [ask, setAsk] = useState(false);
  const [password, setPassword] = useState<string | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
    await act.run(() => adminApi<{ temporary_password: string }>(`/users/${userId}/restore`, { reason }), {
      refresh: false,
      onOk: (d) => setPassword(d.temporary_password),
    });
  }

  if (password) return <CredentialsBox title="استُعيد الحساب: كلمة المرور المؤقتة" login={login} password={password} onClose={() => window.location.reload()} />;
  if (!ask) return <button type="button" className={btnGhost} onClick={() => setAsk(true)}>استعادة</button>;
  return (
    <form onSubmit={onSubmit} className="flex flex-wrap items-center gap-2">
      <input name="reason" required minLength={3} maxLength={500} className={inputCls} placeholder="سبب الاستعادة" />
      <button type="submit" className={btnPrimary} disabled={act.busy || !act.ready}>{act.busy ? 'جارٍ…' : 'تأكيد الاستعادة'}</button>
      <button type="button" className={btnGhost} onClick={() => setAsk(false)}>إلغاء</button>
    </form>
  );
}
