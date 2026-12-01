'use client';

import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** استعادة حلقة محذوفة (تعود موقوفة مؤرشفة بتسجيلات طلابها)، أو حذفها نهائياً مع سجلاتها بكتابة «حذف» (spec/94) */
export function DeletedCircleActions({ circleId, name }: { circleId: string; name: string }) {
  const restore = useAction();
  const purge = useAction();
  const [confirm, setConfirm] = useState(false);
  const [typed, setTyped] = useState('');

  return (
    <div className="flex flex-col items-end gap-2">
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className={btnPrimary}
          disabled={restore.busy || !restore.ready}
          onClick={() =>
            restore.run(() => rpc<{ restored_enrollments: number; skipped_enrollments: number }>('restore_deleted_circle', { p_circle: circleId }), {
              success: 'استُعيدت موقوفة في الأرشيف',
            })
          }
        >
          {restore.busy ? '…' : 'استعادة'}
        </button>
        {!confirm ? (
          <button type="button" className={btnDanger} onClick={() => setConfirm(true)}>
            حذف نهائي
          </button>
        ) : null}
      </div>
      {confirm ? (
        <div className="flex flex-wrap items-center gap-2">
          <label htmlFor={`purge-${circleId}`} className="text-sm font-bold text-bad-fg">
            حذف «{name}» وكل سجلاتها نهائياً؟ اكتب «حذف» :
          </label>
          <input id={`purge-${circleId}`} value={typed} onChange={(e) => setTyped(e.target.value)} className={`${inputCls} h-9 w-24`} />
          <button
            type="button"
            className={btnDanger}
            disabled={purge.busy || !purge.ready || typed.trim() !== 'حذف'}
            onClick={() => purge.run(() => rpc('delete_circle', { p_circle: circleId, p_force: true }))}
          >
            {purge.busy ? '…' : 'احذف نهائياً'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setConfirm(false)}>
            تراجع
          </button>
        </div>
      ) : null}
      {restore.error ? <Notice kind="error">{restore.error}</Notice> : null}
      {restore.done ? <Notice kind="success">{restore.done}</Notice> : null}
      {purge.error ? <Notice kind="error">{purge.error}</Notice> : null}
    </div>
  );
}
