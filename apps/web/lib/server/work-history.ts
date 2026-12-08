// السجل السابق لكل طالب (آخر أعمال مسجَّلة قبل اليوم) للوحة التسجيل الكاملة: في «اليوم» للمعلم وفي «أعمال اليوم» بصفحة الحلقة.
// فصل التقدم بين البرامج (spec/106): بطلب واحد circle_work_history — لكل طالب أعمال برنامجه الحالي فقط بحده،
// ومعها آخر حفظ جديد ولو كثرت المراجعات بعده؛ ومن لا يقرأ المعلم تسميعه لا يُعاد.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { HistoryItem } from '@/app/(app)/today/TeacherBoard';

const CAP = 12;
type Row = { work_date: string; kind: HistoryItem['kind']; quarters: number; note: string | null; start_idx: number | null; end_idx: number | null; program: string | null };

export async function loadWorkHistory(supabase: SupabaseClient, circleId: string, students: { student_id: string }[], date: string): Promise<Record<string, HistoryItem[]>> {
  const history: Record<string, HistoryItem[]> = {};
  if (!students.length) return history;
  const { data, error } = await supabase.rpc('circle_work_history', { p_circle: circleId, p_students: students.map((s) => s.student_id), p_limit: CAP, p_before: date });
  if (error) throw new Error(error.message);
  for (const [sid, rows] of Object.entries((data ?? {}) as Record<string, Row[]>)) {
    if (rows.length) history[sid] = rows.map((r) => ({ date: r.work_date, kind: r.kind, quarters: r.quarters, note: r.note, start: r.start_idx, end: r.end_idx, program: r.program }));
  }
  return history;
}
