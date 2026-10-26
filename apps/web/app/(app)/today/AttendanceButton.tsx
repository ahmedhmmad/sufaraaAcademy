'use client';

import { btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function AttendanceButton() {
  const { busy, error, ready, run } = useAction();
  return (
    <div className="flex flex-wrap items-center gap-3">
      <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('record_teacher_attendance', { p_client_op_id: crypto.randomUUID() }))}>
        {busy ? 'جارٍ التسجيل…' : 'أُقرّ بحضوري اليوم'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
