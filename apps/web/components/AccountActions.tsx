'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { Badge, btnDanger, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { adminApi } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** إدارة حساب: حالته (مفعَّل/معطَّل)، إعادة تعيين كلمة المرور، وتعطيله أو تفعيله بسبب مسجَّل. الفرض الفعلي في الخادم والقاعدة. */
export function AccountActions({ userId, login, active, canReset, canToggle, canDelete = false, afterDeleteHref }: { userId: string; login: string; active: boolean; canReset: boolean; canToggle: boolean; canDelete?: boolean; afterDeleteHref?: string }) {
  const reset = useAction();
  const toggle = useAction();
  const del = useAction();
  const router = useRouter();
  const [askDelete, setAskDelete] = useState(false);

  async function onDelete(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
    await del.run(() => adminApi(`/users/${userId}/delete`, { reason }), {
      success: 'تم حذف المستخدم ونُقل إلى أرشيف المستخدمين',
      refresh: false,
      onOk: () => setTimeout(() => router.push(afterDeleteHref ?? '/staff'), 1800),
    });
  }
  const [creds, setCreds] = useState<string | null>(null);
  const [askReason, setAskReason] = useState(false);

  async function onToggle(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
    await toggle.run(() => adminApi(`/users/${userId}/${active ? 'disable' : 'enable'}`, { reason }), {
      success: active ? 'عُطِّل الحساب' : 'فُعِّل الحساب',
      onOk: () => setAskReason(false),
    });
  }

  if (creds) return <CredentialsBox title="كلمة مرور مؤقتة جديدة" login={login} password={creds} onClose={() => setCreds(null)} />;
  return (
    <div className="space-y-3">
      <div className="flex items-center gap-2 text-sm">
        <span className="text-ink-muted">حالة الحساب:</span>
        <Badge tone={active ? 'green' : 'red'}>{active ? 'مفعَّل' : 'معطَّل'}</Badge>
      </div>
      {!active ? <p className="text-xs text-ink-muted">الحساب المعطَّل لا يستطيع الدخول. بعد التفعيل أعد تعيين كلمة المرور إن لزم.</p> : null}
      <div className="flex flex-wrap items-center gap-2">
        {canReset ? (
          <button
            type="button"
            className={btnGhost}
            disabled={reset.busy || !reset.ready}
            onClick={() => reset.run(() => adminApi<{ temporary_password: string }>(`/users/${userId}/reset-password`, {}), { onOk: (d) => setCreds(d.temporary_password) })}
          >
            {reset.busy ? 'جارٍ…' : 'إعادة تعيين كلمة المرور'}
          </button>
        ) : null}
        {canToggle && !askReason ? (
          <button type="button" className={active ? btnDanger : btnPrimary} onClick={() => setAskReason(true)}>
            {active ? 'تعطيل الحساب' : 'تفعيل الحساب'}
          </button>
        ) : null}
        {canDelete && !askDelete ? (
          <button type="button" className={btnDanger} onClick={() => setAskDelete(true)}>
            حذف المستخدم
          </button>
        ) : null}
      </div>
      {askDelete ? (
        <form onSubmit={onDelete} className="flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">سبب الحذف (3 أحرف فأكثر، يُسجَّل في التدقيق). يُحذف حساب الدخول ويبقى سجله التاريخي</span>
            <input name="reason" required minLength={3} maxLength={500} className={`${inputCls} min-w-64`} />
          </label>
          <button type="submit" className={btnDanger} disabled={del.busy || !del.ready}>
            {del.busy ? '…' : 'تأكيد الحذف'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setAskDelete(false)}>
            إلغاء
          </button>
        </form>
      ) : null}
      {del.error ? <Notice kind="error">{del.error}</Notice> : null}
      {del.done ? <Notice kind="success">{del.done}</Notice> : null}
      {askReason ? (
        <form onSubmit={onToggle} className="flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">{active ? 'سبب التعطيل' : 'سبب التفعيل'} (3 أحرف فأكثر، يُسجَّل في التدقيق)</span>
            <input name="reason" required minLength={3} maxLength={500} className={`${inputCls} min-w-64`} />
          </label>
          <button type="submit" className={active ? btnDanger : btnPrimary} disabled={toggle.busy || !toggle.ready}>
            {toggle.busy ? '…' : active ? 'تأكيد التعطيل' : 'تأكيد التفعيل'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setAskReason(false)}>
            إلغاء
          </button>
        </form>
      ) : null}
      {reset.error ? <Notice kind="error">{reset.error}</Notice> : null}
      {toggle.error ? <Notice kind="error">{toggle.error}</Notice> : null}
      {toggle.done ? <Notice kind="success">{toggle.done}</Notice> : null}
    </div>
  );
}
