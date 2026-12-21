import type { SupabaseClient } from '@supabase/supabase-js';
import type { CourseState } from '@/lib/course-states';
import type { MeFull } from '@/lib/me';
import { inScope, roleScope } from './role-scope';

/** دورات نطاق المستخدم بحالتها، مقصوصة على دوره النشط (D167) */
export async function loadCourseStates(supabase: SupabaseClient, me: MeFull): Promise<CourseState[]> {
  const [{ data, error }, scope] = await Promise.all([supabase.rpc('course_states'), roleScope(supabase, me)]);
  if (error) throw new Error(`course_states: ${error.message}`);
  return inScope((data ?? []) as CourseState[], scope);
}
