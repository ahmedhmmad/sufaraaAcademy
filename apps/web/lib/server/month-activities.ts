// فعاليات الشهر لتقرير الحلقة (D141): لقطة التقرير المعتمد أو الحالية، تُضاف إلى بيانات التصدير نفسها
// فيتطابق Excel وPDF والشاشة. من لا يملك قراءتها لا يرى القسم، ولا يفشل التقرير بسببه.
// D246: وأنشطة «أعمال اليوم» (نشاط الحلقة أو نشاط طالب) في القسم نفسه بنوع «نشاط يومي» وعدد من شهده.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { MonthActivity } from '@/lib/activities';
import type { CircleExport } from '@/lib/reports/circle-export';

export async function withMonthActivities(supabase: SupabaseClient, d: CircleExport): Promise<CircleExport> {
  const [{ data, error }, day] = await Promise.all([
    supabase.rpc('circle_month_activities', { p_circle: d.circle.id, p_period: d.period }),
    supabase
      .from('student_attendance')
      .select('student_id, work_date, activity')
      .eq('circle_id', d.circle.id)
      .gte('work_date', d.period)
      .lte('work_date', d.period_end)
      .not('activity', 'is', null),
  ]);
  const events = error ? [] : ((data ?? []) as MonthActivity[]);
  return { ...d, activities: [...events, ...dayActivities(d, (day.data ?? []) as DayRow[])].sort((a, b) => a.date.localeCompare(b.date)) };
}

type DayRow = { student_id: string; work_date: string; activity: string };

/** نشاط واحد لكل (يوم، نص): عدد من شهده، واسم الطالب إن كان وحده */
export function dayActivities(d: { rows: { student_id: string; name: string }[] }, rows: DayRow[]): MonthActivity[] {
  const names = new Map(d.rows.map((r) => [r.student_id, r.name]));
  const groups = new Map<string, DayRow[]>();
  for (const r of rows) {
    const k = `${r.work_date}|${r.activity}`;
    groups.set(k, [...(groups.get(k) ?? []), r]);
  }
  return [...groups.values()].map(([first, ...rest]) => [first!, ...rest] as [DayRow, ...DayRow[]]).map((g) => ({
    id: `day:${g[0].work_date}:${g[0].activity}`,
    date: g[0].work_date,
    kind: 'other',
    kind_ar: 'نشاط يومي',
    title: g.length === 1 && names.get(g[0].student_id) ? `${g[0].activity} (${names.get(g[0].student_id)})` : g[0].activity,
    status: 'done',
    attendees: g.length,
    teacher_report: null,
    reason: null,
    honorees: [],
  }));
}
