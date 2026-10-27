'use client';

import { Icon } from '@/components/icons';
import { btnGhost, btnGold, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** تحضير سريع: تسجيل من لم يُسجَّل حضوره حاضراً دفعة واحدة (ثم يعدّل المعلم الغائب والمتأخر). لا يمسّ من سُجّل حضوره. */
export function MarkAllPresent({ circleId, date, studentIds, dark = false }: { circleId: string; date: string; studentIds: string[]; dark?: boolean }) {
  const { busy, error, ready, run } = useAction();
  if (!studentIds.length) return null;
  return (
    <div className="flex flex-wrap items-center gap-2">
      <button
        type="button"
        className={dark ? btnGold : btnGhost}
        disabled={busy || !ready}
        onClick={() => run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: studentIds.map((id) => ({ student_id: id, status: 'present' })) }))}
      >
        {Icon.check('h-5 w-5')} {busy ? 'جارٍ التسجيل…' : `تحضير سريع: تسجيل المتبقي (${studentIds.length}) حاضراً`}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
