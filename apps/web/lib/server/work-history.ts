// السجل السابق لكل طالب (آخر أعمال مسجَّلة قبل اليوم) للوحة التسجيل الكاملة: في «اليوم» للمعلم وفي «أعمال اليوم» بصفحة الحلقة.
// فصل التقدم بين البرامج (spec/106): لكل طالب أعمال برنامجه الحالي فقط (null = تحفيظ).
import type { SupabaseClient } from '@supabase/supabase-js';
import type { HistoryItem } from '@/app/(app)/today/TeacherBoard';
import { samePrograms } from '@/lib/program-filter';

export async function loadWorkHistory(supabase: SupabaseClient, students: { student_id: string; program: string | null }[], date: string): Promise<Record<string, HistoryItem[]>> {
  const history: Record<string, HistoryItem[]> = {};
  if (!students.length) return history;
  const programOf = new Map(students.map((s) => [s.student_id, s.program]));
  const { data: rows, error } = await supabase
    .from('student_work')
    .select('student_id, work_date, kind, quarters, note, start_idx, end_idx, program')
    .in('student_id', [...programOf.keys()])
    .is('voided_at', null)
    .lt('work_date', date)
    .order('work_date', { ascending: false })
    .limit(students.length * 24);
  if (error) throw new Error(error.message);
  for (const r of rows ?? []) {
    if (!samePrograms(r.program, programOf.get(r.student_id))) continue;
    const list = (history[r.student_id] ??= []);
    if (list.length < 12) list.push({ date: r.work_date, kind: r.kind, quarters: r.quarters, note: r.note, start: r.start_idx, end: r.end_idx, program: r.program });
  }
  return history;
}
