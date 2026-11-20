'use client';

import { useState } from 'react';
import { btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** إعادة التقديم باسم المشرف (عمل جديد بصلاحياته الآن)، أو الإغلاق بسبب. إقرار المعلم بحضوره لا يُعاد: يُصحَّح من «حضور المعلمين». */
export function RejectionActions({ id, version, resubmittable }: { id: string; version: number; resubmittable: boolean }) {
  const { busy, error, ready, run } = useAction();
  const [closing, setClosing] = useState(false);
  const [note, setNote] = useState('');

  return (
    <div className="flex w-full max-w-sm flex-col gap-2 sm:w-auto">
      {resubmittable ? (
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready}
          onClick={() => run(() => rpc('resubmit_sync_rejection', { p_id: id, p_expected_version: version }), { success: 'أُعيد تقديمه باسمك' })}
        >
          إعادة التقديم باسمي
        </button>
      ) : (
        <p className="text-sm text-ink-muted">إقرار المعلم بحضوره يُصحَّح من «حضور المعلمين»، ثم يُغلق هنا.</p>
      )}
      {closing ? (
        <form
          className="flex flex-col gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            void run(() => rpc('dismiss_sync_rejection', { p_id: id, p_note: note, p_expected_version: version }), { success: 'أُغلق' });
          }}
        >
          <input className={inputCls} value={note} onChange={(e) => setNote(e.target.value)} maxLength={500} placeholder="سبب الإغلاق" aria-label="سبب الإغلاق" />
          <button type="submit" className={btnGhost} disabled={busy || !ready || !note.trim()}>
            تأكيد الإغلاق
          </button>
        </form>
      ) : (
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => setClosing(true)}>
          إغلاق دون إعادة
        </button>
      )}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
