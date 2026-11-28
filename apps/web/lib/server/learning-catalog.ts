import { createSupabaseServer } from '@/lib/supabase/server';
import type { CatalogCourse } from '@/lib/learning-catalog';

export async function publishedLearningCourses(): Promise<CatalogCourse[]> {
  const client = await createSupabaseServer();
  const { data, error } = await client.rpc('learning_catalog');
  if (error) throw new Error('Unable to load published courses');
  return (data ?? []) as CatalogCourse[];
}
