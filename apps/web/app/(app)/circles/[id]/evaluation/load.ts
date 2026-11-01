import type { SupabaseClient } from '@supabase/supabase-js';
import type { CourseResultsExport } from '@/lib/reports/course-results-xlsx';

interface WfAction { cycle: number; action: string; actor_name: string | null; actor_title: string | null }

/** بيانات تصدير نتائج الدورة (Excel و PDF): الصلاحية من get_course_evaluation في القاعدة */
export async function loadCourseResults(supabase: SupabaseClient, circleId: string): Promise<CourseResultsExport | null> {
  const { data: course } = await supabase.from('courses').select('id').eq('circle_id', circleId).maybeSingle();
  if (!course) return null;
  const [{ data, error }, { data: circle }, { data: wf }] = await Promise.all([
    supabase.rpc('get_course_evaluation', { p_course: course.id }),
    supabase.from('circles').select('centers(name)').eq('id', circleId).maybeSingle(),
    supabase.rpc('get_workflow', { p_entity_type: 'course_result', p_entity_id: course.id }),
  ]);
  if (error || !data) return null;
  const w = wf as { cycle: number; actions: WfAction[] } | null;
  const approved_by =
    data.course.results_status === 'approved' && w
      ? w.actions.filter((a) => a.cycle === w.cycle && a.action === 'approve').map((a) => `${a.actor_title ?? ''} (${a.actor_name ?? ''})`).join(' ثم ')
      : '';
  const center = (circle as { centers?: { name?: string } } | null)?.centers?.name ?? '';
  return { course: data.course, center, approved_by, assessments: data.assessments, students: data.students };
}
