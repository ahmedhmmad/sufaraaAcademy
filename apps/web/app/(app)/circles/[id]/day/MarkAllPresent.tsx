'use client';

import { btnGhost, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** تسجيل كل طلاب الحلقة حاضرين دفعة واحدة (ثم يعدّل المعلم الغائب والمتأخر). لا يمسّ من سُجّل حضوره. */
export function MarkAllPresent({ circleId, date, studentIds }: { circleId: string; date: string; studentIds: string[] }) {
  const { busy, error, ready, run } = useAction();
  if (!studentIds.length) return null;
  return (
    <div className="flex flex-wrap items-center gap-2">
      <button
        type="button"
        className={btnGhost}
        disabled={busy || !ready}
        onClick={() =>
          run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: studentIds.map((id) => ({ student_id: id, status: 'present' })) }))
        }
      >
        {busy ? 'جارٍ التسجيل…' : 'تسجيل من لم يُسجَّل حضوره: حاضر'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
