// بيانات كشف الحلقات/الدورات القائمة (D112) بصلاحيات المستخدم (RLS): الاسم والمركز والمعلم الرئيسي،
// وتاريخا البداية والنهاية المتوقعة (من بيانات الدورة، وإلا من ملف الحلقة)، وعدد الطلاب النشطين، والنظام.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { CourseListRow, ListKind } from '@/lib/reports/courses-list-xlsx';

export async function loadCirclesList(supabase: SupabaseClient, kind: ListKind): Promise<CourseListRow[]> {
  const [circles, teachers, enrolled] = await Promise.all([
    supabase.from('circles').select('id, name, start_date, plan_end_date, delivery_mode, centers(name), courses(start_date, end_date), programs(code, short_name), sub_code').eq('type', kind).eq('active', true),
    supabase.from('circle_teachers').select('circle_id, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    supabase.from('enrollments').select('circle_id').eq('status', 'active'),
  ]);
  const err = circles.error ?? teachers.error ?? enrolled.error;
  if (err) throw new Error(err.message);

  const teacherOf = new Map<string, string>();
  for (const t of teachers.data ?? []) teacherOf.set(t.circle_id, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '');
  const count = new Map<string, number>();
  for (const e of enrolled.data ?? []) count.set(e.circle_id, (count.get(e.circle_id) ?? 0) + 1);

  type Dates = { start_date: string | null; end_date: string | null };
  // «القائمة» = نشطة وفيها طلاب مسجَّلون الآن؛ النشطة الفارغة لا تظهر (بطلب المالك، فلا حاجة لتعطيلها)
  return (circles.data ?? []).filter((c) => (count.get(c.id) ?? 0) > 0).map((c) => {
    const raw = c.courses as unknown as Dates[] | Dates | null;
    const k = Array.isArray(raw) ? raw[0] : raw;
    return {
      center: (c.centers as unknown as { name: string } | null)?.name ?? '',
      code: (c.sub_code as string | null) ?? (c.programs as unknown as { code: string | null } | null)?.code ?? null,
      // الاسم المختصر من الكتالوج إن وُجد (D136)، وإلا اسم الحلقة
      course: (c.programs as unknown as { short_name: string | null } | null)?.short_name || c.name,
      teacher: teacherOf.get(c.id) || null,
      start_date: k?.start_date ?? c.start_date ?? null,
      end_date: k?.end_date ?? c.plan_end_date ?? null,
      students: count.get(c.id) ?? 0,
      delivery_mode: c.delivery_mode ?? null,
    };
  });
}
