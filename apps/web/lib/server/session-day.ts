import type { SupabaseClient } from '@supabase/supabase-js';
import { calendarDay, recordingDay, unfinishedCount, type RecordedStudent } from '../recording-day';

/**
 * يوم الجلسة عند فتح شاشة المعلم بلا تاريخ: أمس بين منتصف الليل و4:00 ما دام رصده بدأ ولم يكتمل، وإلا null (يوم المركز).
 * نهاراً لا يطلب شيئاً من الخادم.
 */
export async function sessionDay(supabase: SupabaseClient, now: Date = new Date()): Promise<string | null> {
  const current = recordingDay(now);
  if (current === calendarDay(now)) return null;
  const { data, error } = await supabase.rpc('list_teacher_day', { p_date: current });
  if (error) return null; // الشاشة نفسها تعرض الخطأ إن بقي
  const day = data as { work_enabled: boolean; circles: { id: string; type: string; closed: boolean }[] };
  if (!day.work_enabled) return null;
  const left = await Promise.all(
    day.circles.filter((c) => !c.closed).map(async (c) => {
      const res = await supabase.rpc('list_circle_day', { p_circle: c.id, p_work_date: current });
      const board = res.data as { recording_mode?: string; students?: RecordedStudent[] } | null;
      if (res.error || !board || board.recording_mode === 'weekly') return 0;
      return unfinishedCount(board.students ?? [], c.type === 'course');
    }),
  );
  return left.some((n) => n > 0) ? current : null;
}
