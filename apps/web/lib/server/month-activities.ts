// فعاليات الشهر لتقرير الحلقة (D141): لقطة التقرير المعتمد أو الحالية، تُضاف إلى بيانات التصدير نفسها
// فيتطابق Excel وPDF والشاشة. من لا يملك قراءتها لا يرى القسم، ولا يفشل التقرير بسببه.
// D246: وأنشطة «أعمال اليوم» في ملخص مستقل آخر التقرير («ملخص أنشطة الشهر»): نشاط الحلقة مرة واحدة «الحلقة كلها»،
// ونشاط الطالب وحده باسمه (لا يتكرر طالباً طالباً ما دام مع نشاط الحلقة في يومه).
import type { SupabaseClient } from '@supabase/supabase-js';
import type { MonthActivity } from '@/lib/activities';
import type { CircleExport, DayActivity } from '@/lib/reports/circle-export';

export async function withMonthActivities(supabase: SupabaseClient, d: CircleExport): Promise<CircleExport> {
  const [{ data, error }, day] = await Promise.all([
    supabase.rpc('circle_month_activities', { p_circle: d.circle.id, p_period: d.period }),
    loadDayActivities(supabase, d.circle.id, d.period, d.period_end, d.rows),
  ]);
  return { ...d, activities: error ? [] : ((data ?? []) as MonthActivity[]), dayActivities: day };
}

export async function loadDayActivities(
  supabase: SupabaseClient,
  circleId: string,
  from: string,
  to: string,
  students: { student_id: string; name: string }[],
): Promise<DayActivity[]> {
  const [att, circ] = await Promise.all([
    supabase.from('student_attendance').select('student_id, work_date, activity').eq('circle_id', circleId).gte('work_date', from).lte('work_date', to).not('activity', 'is', null),
    supabase.from('circle_day_activities').select('work_date, text').eq('circle_id', circleId).gte('work_date', from).lte('work_date', to),
  ]);
  return dayActivities(students, (att.data ?? []) as DayRow[], (circ.data ?? []) as { work_date: string; text: string }[]);
}

type DayRow = { student_id: string; work_date: string; activity: string };

/** نشاط واحد لكل (يوم، نص): «الحلقة كلها» إن كان نشاط الحلقة، وإلا اسم الطالب أو أسماء من شهده */
export function dayActivities(students: { student_id: string; name: string }[], rows: DayRow[], circle: { work_date: string; text: string }[] = []): DayActivity[] {
  const names = new Map(students.map((r) => [r.student_id, r.name]));
  const whole = new Set(circle.map((c) => `${c.work_date}|${c.text}`));
  const groups = new Map<string, DayRow[]>();
  for (const r of rows) {
    const k = `${r.work_date}|${r.activity}`;
    groups.set(k, [...(groups.get(k) ?? []), r]);
  }
  return [...groups.entries()]
    .map(([k, g]) => {
      const first = g[0]!;
      const who = whole.has(k)
        ? `الحلقة كلها (${g.length})`
        : g.map((x) => names.get(x.student_id)).filter(Boolean).join('، ') || `${g.length} طلاب`;
      return { date: first.work_date, text: first.activity, who, count: g.length, circle: whole.has(k) };
    })
    .sort((a, b) => a.date.localeCompare(b.date) || Number(b.circle) - Number(a.circle));
}
