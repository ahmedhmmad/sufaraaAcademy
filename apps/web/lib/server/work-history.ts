// السجل السابق لكل طالب (آخر أعمال مسجَّلة قبل اليوم) للوحة التسجيل الكاملة: في «اليوم» للمعلم وفي «أعمال اليوم» بصفحة الحلقة.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { HistoryItem } from '@/app/(app)/today/TeacherBoard';

export async function loadWorkHistory(supabase: SupabaseClient, studentIds: string[], date: string): Promise<Record<string, HistoryItem[]>> {
  const history: Record<string, HistoryItem[]> = {};
  if (!studentIds.length) return history;
  const { data: rows, error } = await supabase
    .from('student_work')
    .select('student_id, work_date, kind, quarters, note, start_idx, end_idx')
    .in('student_id', studentIds)
    .is('voided_at', null)
    .lt('work_date', date)
    .order('work_date', { ascending: false })
    .limit(studentIds.length * 12);
  if (error) throw new Error(error.message);
  for (const r of rows ?? []) {
    const list = (history[r.student_id] ??= []);
    if (list.length < 12) list.push({ date: r.work_date, kind: r.kind, quarters: r.quarters, note: r.note, start: r.start_idx, end: r.end_idx });
  }
  return history;
}
