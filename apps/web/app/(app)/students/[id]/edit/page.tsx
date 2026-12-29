import { circleName } from '@/lib/circle-label';
// تعديل الطالب (D147، D148، وD173: لكل الأدوار بصلاحية students.edit في نطاقها): حقوله كلها، و«الحفظ والاتجاه» بصلاحية
// students.edit_progress، وتحتها التسجيل وأولياء الأمور والحساب.
import { notFound } from 'next/navigation';
import { AccountActions } from '@/components/AccountActions';
import { KindTag } from '@/components/CircleKind';
import { Badge, Card, PageHeader, Table, td } from '@/components/ui';
import { GUARDIAN_RELATION } from '@/lib/labels';
import { can } from '@/lib/me';
import { loadTeacherFormOptions } from '@/lib/server/teacher-student-form';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { TeacherStudentForm } from '../../TeacherStudentForm';
import type { StudentDetailsData } from '../StudentDetails';

export default async function StudentEditPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const opts = await loadTeacherFormOptions(supabase, me.profile.id);
  const [{ data: student }, { data: details, error }, { data: enrollments }, { data: guardians }, { data: prog }, { data: rightsRaw }] = await Promise.all([
    supabase.from('students').select('id, home_center_id, pending_identity, profiles!students_profile_id_fkey(id, full_name, username, gender, active)').eq('id', id).maybeSingle(),
    supabase.rpc('get_student_details', { p_student: id }),
    supabase
      .from('enrollments')
      .select('id, status, circle_id, program, course_program_id, start_date, end_date, circles(name, group_note, type, programs, center_id)')
      .eq('student_id', id)
      .order('start_date', { ascending: false }),
    supabase.from('guardian_students').select('guardian_id, relation, is_primary, profiles(full_name, phone)').eq('student_id', id),
    supabase.from('student_progress').select('start_juz, direction').eq('student_id', id).maybeSingle(),
    supabase.rpc('student_edit_rights', { p_student: id }),
  ]);
  const rights = (rightsRaw ?? {}) as { edit?: boolean; edit_progress?: boolean; last_idx?: number | null };
  if (!student || error || !rights.edit) notFound();
  // تسجيله القائم: في حلقة يدرّسها الفاعل إن وُجد، وإلا أحدث تسجيل قائم (كالدالة save_student)
  const active = (enrollments ?? []).filter((e) => e.status === 'active');
  const en = active.find((e) => opts.circles.some((c) => c.id === e.circle_id)) ?? active[0];
  if (!en) notFound();
  // D297: من يدرّسه في دورة وحدها لا يرى حقول التحفيظ
  const taught = active.map((e) => opts.circles.find((c) => c.id === e.circle_id)).filter((c) => !!c);
  const courseOnly = taught.length > 0 && taught.every((c) => c.type === 'course');
  const enCircle = en.circles as unknown as { name: string; type: 'hifz' | 'course'; programs: string[] | null; center_id: string };
  const circle = opts.circles.find((c) => c.id === en.circle_id) ?? { id: en.circle_id as string, name: enCircle.name, center: enCircle.center_id, type: enCircle.type, programs: enCircle.programs ?? [] };
  const d = details as StudentDetailsData;
  const p = student.profiles as unknown as { id: string; full_name: string; username: string | null; gender: string | null; active: boolean };

  return (
    <>
      <PageHeader title={`تعديل: ${p.full_name}`} actions={student.pending_identity ? <Badge tone="gold">بيانات ناقصة</Badge> : undefined} />
      <TeacherStudentForm
        {...opts}
        student={{
          id,
          full_name: p.full_name,
          gender: p.gender,
          login: p.username,
          circle,
          program: en.program as string | null,
          course_program: en.course_program_id as string | null,
          whatsapp_hint: d.whatsapp ? d.whatsapp.replace(/^[+]/, '00') : d.whatsapp_last4 ? `••••${d.whatsapp_last4}` : null,
          guardian_hint: d.guardian_phone ? d.guardian_phone.replace(/^[+]/, '00') : d.guardian_phone_last4 ? `••••${d.guardian_phone_last4}` : null,
          plan_pages: d.month_plan ? String(Math.round((d.month_plan / 4) * 100) / 100) : '',
          national_id_hint: d.national_id,
          pending_identity: !!student.pending_identity,
          birth_date: d.birth_date,
          birth_set: !!d.birth_set,
          course_only: courseOnly,
          delivery_mode: d.delivery_mode,
          memorized_juz: d.memorized_juz,
          ahkam_courses: d.ahkam_courses,
          start_date: en.start_date as string,
          // الحفظ والاتجاه (D173، يعدّل D78): بلا قفل، لمن له students.edit_progress، وآخر موضع وصله
          plan: { start_juz: (prog?.start_juz as number | undefined) ?? 1, direction: prog?.direction === 'desc' ? 'desc' : 'asc', last_idx: rights.last_idx ?? null, editable: !!rights.edit_progress },
        }}
      />
      <div className="mt-6 grid items-start gap-6 lg:grid-cols-2">
        {p.username && !student.pending_identity ? (
          <Card title="الحساب">
            <AccountActions userId={p.id} login={p.username} active={p.active} canReset canToggle={can(me, 'users.disable', student.home_center_id as string)} />
          </Card>
        ) : null}
        {guardians?.length ? (
          <Card title="أولياء الأمور">
            <ul className="divide-y divide-line-soft text-sm">
              {guardians.map((g) => {
                const gp = g.profiles as unknown as { full_name: string; phone: string | null } | null;
                return (
                  <li key={g.guardian_id} className="flex flex-wrap items-center gap-2 py-2.5">
                    <span className="font-bold text-navy">{gp?.full_name ?? '—'}</span>
                    {gp?.phone ? <span dir="ltr" className="text-ink-muted">{gp.phone.replace(/^[+]/, '00')}</span> : null}
                    <Badge tone={g.is_primary ? 'amber' : 'gray'}>{g.is_primary ? 'الأساسي' : GUARDIAN_RELATION[g.relation]}</Badge>
                  </li>
                );
              })}
            </ul>
          </Card>
        ) : null}
        <div className="lg:col-span-2">
          <Card title="التسجيل في الحلقات">
            <Table head={['الحلقة', 'من', 'إلى', 'الحالة']}>
              {(enrollments ?? []).map((e) => {
                const c = e.circles as unknown as { name: string; type: string } | null;
                return (
                  <tr key={e.id}>
                    <td className={td}>{c ? <span className="flex flex-wrap items-center gap-2"><b className="text-navy">{circleName(c)}</b><KindTag type={c.type} short /></span> : '—'}</td>
                    <td className={`${td} tabular-nums`}>{e.start_date}</td>
                    <td className={`${td} tabular-nums`}>{e.end_date ?? '—'}</td>
                    <td className={td}><Badge tone={e.status === 'active' ? 'green' : 'gray'}>{e.status === 'active' ? 'قائم' : e.status === 'ended' ? 'منتهٍ' : 'منقول'}</Badge></td>
                  </tr>
                );
              })}
            </Table>
          </Card>
        </div>
      </div>
    </>
  );
}
