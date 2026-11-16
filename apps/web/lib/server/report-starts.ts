import type { SupabaseClient } from '@supabase/supabase-js';
import { describeStart, nextStartFromNotes, type NextStart } from '@/lib/reports/next-start';

/**
 * نقطة البداية المقترحة لكل طالب في الحلقة من آخر تقرير شهري سابق كُتب نطاقه في الملاحظات (D106).
 * `before`: تاريخ بداية الشهر (YYYY-MM-DD)؛ التقارير الأقدم منه فقط (للتقرير الجاري نفسه تُستبعد).
 * الصلاحية بسياسات RLS (المعلم يرى حلقاته فقط).
 */
export async function reportStarts(supabase: SupabaseClient, circleId: string, before?: string): Promise<Record<string, NextStart & { label: string }>> {
  let q = supabase.from('monthly_reports').select('id, period').eq('circle_id', circleId).order('period', { ascending: false }).limit(6);
  if (before) q = q.lt('period', before);
  const { data: reports } = await q;
  const out: Record<string, NextStart & { label: string }> = {};
  for (const rep of (reports ?? []) as { id: string; period: string }[]) {
    const { data: rows } = await supabase.from('monthly_report_rows').select('student_id, teacher_notes').eq('report_id', rep.id);
    for (const r of (rows ?? []) as { student_id: string; teacher_notes: string | null }[]) {
      if (out[r.student_id]) continue; // الأحدث أولاً
      const n = nextStartFromNotes(r.teacher_notes);
      if (n) out[r.student_id] = { ...n, label: describeStart(n) };
    }
  }
  return out;
}
