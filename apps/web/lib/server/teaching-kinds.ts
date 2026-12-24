// spec/125: صفة المعلم (تحفيظ/دورات) التي تحدد ما يظهر له.
import type { requireSession } from './session';

export type TeachingKind = 'hifz' | 'course';

export async function getTeachingKinds(supabase: Awaited<ReturnType<typeof requireSession>>['supabase'], userId?: string): Promise<TeachingKind[]> {
  const { data, error } = await supabase.rpc('teaching_kinds', { p_user: userId ?? null });
  // تعذّر القراءة لا يُظهر زراً ليس له: القاعدة تفرض المنع على أي حال
  if (error) return [];
  return (data ?? []) as TeachingKind[];
}
