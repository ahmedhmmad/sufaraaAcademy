// بيانات ملف طلاب الحلقة (D173، spec/71 م-2): الطلاب القائمون في الحلقة ممن يعدّلهم المستخدم، بما في النظام،
// واستنتاج الاتجاه وآخر موضع من ملاحظات التقارير المستوردة. بعميل المستخدم نفسه: الصلاحيات في القاعدة.
import type { SupabaseClient } from '@supabase/supabase-js';
import { inferFromNotes, type Inference, type NoteRow, type SheetMeta, type SheetStudent } from '@/lib/import/students-sheet';

interface Details {
  full_name: string;
  gender: 'm' | 'f' | null;
  birth_date: string | null;
  national_id: string | null;
  whatsapp: string | null;
  guardian_phone: string | null;
  memorized_juz: number | null;
  month_plan: number | null;
}

export async function loadStudentsSheet(supabase: SupabaseClient, circleId: string): Promise<{ meta: SheetMeta; rows: SheetStudent[]; infer: Map<string, Inference> } | null> {
  const { data: circle } = await supabase.from('circles').select('id, name, type, centers(name)').eq('id', circleId).maybeSingle();
  if (!circle) return null;
  const [{ data: enrolls }, { data: programs }] = await Promise.all([
    supabase.from('enrollments').select('student_id, program').eq('circle_id', circleId).eq('status', 'active'),
    supabase.from('hifz_programs').select('code, name').eq('active', true).is('course_program_id', null).order('position'),
  ]);
  const ids = [...new Set((enrolls ?? []).map((e) => e.student_id as string))];
  const programOf = new Map((enrolls ?? []).map((e) => [e.student_id as string, e.program as string | null]));
  const [{ data: progress }, { data: notes }, perStudent] = await Promise.all([
    ids.length ? supabase.from('student_progress').select('student_id, direction, start_juz').in('student_id', ids) : Promise.resolve({ data: [] }),
    ids.length
      ? supabase.from('monthly_report_rows').select('student_id, teacher_notes, monthly_reports!inner(period)').in('student_id', ids)
      : Promise.resolve({ data: [] }),
    Promise.all(
      ids.map(async (id) => {
        const [d, r] = await Promise.all([supabase.rpc('get_student_details', { p_student: id }), supabase.rpc('student_edit_rights', { p_student: id })]);
        return { id, details: d.data as Details | null, rights: (r.data ?? {}) as { edit?: boolean; edit_progress?: boolean; last_idx?: number | null } };
      }),
    ),
  ]);
  const prog = new Map(((progress ?? []) as { student_id: string; direction: string | null; start_juz: number | null }[]).map((p) => [p.student_id, p]));
  const notesBy = new Map<string, NoteRow[]>();
  for (const n of (notes ?? []) as unknown as { student_id: string; teacher_notes: string | null; monthly_reports: { period: string } }[]) {
    const list = notesBy.get(n.student_id) ?? [];
    list.push({ period: n.monthly_reports.period, notes: n.teacher_notes });
    notesBy.set(n.student_id, list);
  }

  const rows: SheetStudent[] = [];
  const infer = new Map<string, Inference>();
  for (const s of perStudent) {
    if (!s.details || !s.rights.edit) continue;
    const p = prog.get(s.id);
    rows.push({
      student_id: s.id,
      full_name: s.details.full_name,
      national_id: s.details.national_id,
      birth_date: s.details.birth_date,
      gender: s.details.gender,
      guardian_phone: s.details.guardian_phone,
      whatsapp: s.details.whatsapp,
      program: programOf.get(s.id) ?? null,
      direction: p?.direction === 'asc' || p?.direction === 'desc' ? p.direction : null,
      start_juz: p?.start_juz ?? null,
      last_idx: s.rights.last_idx ?? null,
      memorized_juz: s.details.memorized_juz,
      plan_quarters: s.details.month_plan,
      can_progress: !!s.rights.edit_progress,
    });
    infer.set(s.id, inferFromNotes(notesBy.get(s.id) ?? []));
  }
  rows.sort((a, b) => a.full_name.localeCompare(b.full_name, 'ar'));
  const c = circle as unknown as { id: string; name: string; type: 'hifz' | 'course'; centers: { name: string } | null };
  return {
    meta: { circle: { id: c.id, name: c.name, type: c.type }, center: c.centers?.name ?? '', programs: (programs ?? []) as { code: string; name: string }[] },
    rows,
    infer,
  };
}
