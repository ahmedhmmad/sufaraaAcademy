import type { SupabaseClient } from '@supabase/supabase-js';
import type { CourseState } from '@/lib/course-states';
import { courseDates, type CourseRow } from '@/lib/courses-table';
import type { MeFull } from '@/lib/me';
import { inScope, roleScope } from './role-scope';

/** دورات نطاق المستخدم بحالتها، مقصوصة على دوره النشط (D167) */
export async function loadCourseStates(supabase: SupabaseClient, me: MeFull): Promise<CourseState[]> {
  const [{ data, error }, scope] = await Promise.all([supabase.rpc('course_states'), roleScope(supabase, me)]);
  if (error) throw new Error(`course_states: ${error.message}`);
  return inScope((data ?? []) as CourseState[], scope);
}

/** الدورات بحالتها وتاريخي بدايتها ونهايتها (spec/136) */
export async function loadCourseRows(supabase: SupabaseClient, me: MeFull): Promise<CourseRow[]> {
  const [states, { data, error }] = await Promise.all([
    loadCourseStates(supabase, me),
    supabase.from('circles').select('id, start_date, plan_end_date, courses(start_date, end_date)').eq('type', 'course'),
  ]);
  if (error) throw new Error(`course dates: ${error.message}`);
  const dates = new Map((data ?? []).map((c) => [c.id as string, courseDates(c)]));
  return states.map((c) => ({ ...c, ...(dates.get(c.circle_id) ?? { start_date: null, end_date: null }) }));
}
