import { circleLabel } from '@/lib/circle-label';
// بيانات نموذج المعلم لإضافة طلابه وتعديلهم (D147، spec/60): حلقاته الحالية، وبرامج التحفيظ النشطة، ودورات الكتالوج.
import type { SupabaseClient } from '@supabase/supabase-js';
import { checkedAll } from '@/lib/server/query';
import type { TeacherFormCircle } from '@/app/(app)/students/TeacherStudentForm';

export async function loadTeacherFormOptions(supabase: SupabaseClient, userId: string) {
  const [{ data: rows }, { data: hifz }, { data: courses }] = await checkedAll([
    supabase.from('circle_teachers').select('circle_id, circles!inner(id, name, group_note, type, center_id, programs, default_program, active)').eq('user_id', userId).is('valid_to', null).eq('circles.active', true),
    supabase.from('hifz_programs').select('code, name, measure').eq('active', true).is('course_program_id', null).order('position'),
    supabase.from('programs').select('id, name').eq('type', 'course').eq('active', true).order('name'),
  ]);
  const circles = [
    ...new Map(
      (rows ?? []).map((r) => {
        const c = r.circles as unknown as { id: string; name: string; group_note: string | null; type: 'hifz' | 'course'; center_id: string; programs: string[] | null; default_program: string | null };
        return [c.id, { id: c.id, name: circleLabel(c.name, c.group_note), center: c.center_id, type: c.type, programs: c.programs ?? [], default_program: c.default_program } satisfies TeacherFormCircle];
      }),
    ).values(),
  ].sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  return {
    circles,
    hifzPrograms: (hifz ?? []) as { code: string; name: string; measure: string }[],
    coursePrograms: (courses ?? []) as { id: string; name: string }[],
  };
}
