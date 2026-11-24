import type { SupabaseClient } from '@supabase/supabase-js';
import type { CourseSheet } from '@/lib/reports/course-sheet';

/** بيانات كشف الدورة (الشاشة وExcel وPDF): الصلاحية من get_course_sheet في القاعدة */
export async function loadCourseSheet(supabase: SupabaseClient, circleId: string): Promise<CourseSheet | null> {
  const { data: course } = await supabase.from('courses').select('id').eq('circle_id', circleId).maybeSingle();
  if (!course) return null;
  const { data, error } = await supabase.rpc('get_course_sheet', { p_course: course.id });
  if (error || !data) return null;
  return data as CourseSheet;
}
