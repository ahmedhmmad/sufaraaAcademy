// فعاليات الشهر لتقرير الحلقة (D141): لقطة التقرير المعتمد أو الحالية، تُضاف إلى بيانات التصدير نفسها
// فيتطابق Excel وPDF والشاشة. من لا يملك قراءتها لا يرى القسم، ولا يفشل التقرير بسببه.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { MonthActivity } from '@/lib/activities';
import type { CircleExport } from '@/lib/reports/circle-export';

export async function withMonthActivities(supabase: SupabaseClient, d: CircleExport): Promise<CircleExport> {
  const { data, error } = await supabase.rpc('circle_month_activities', { p_circle: d.circle.id, p_period: d.period });
  return { ...d, activities: error ? [] : ((data ?? []) as MonthActivity[]) };
}
