// تعديل المعلم لطالب من طلاب حلقاته (D147، spec/60): الاسم والبرنامج والرقمان وخطة الشهر.
import { notFound } from 'next/navigation';
import { PageHeader } from '@/components/ui';
import { loadTeacherFormOptions } from '@/lib/server/teacher-student-form';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { TeacherStudentForm } from '../../TeacherStudentForm';
import type { StudentDetailsData } from '../StudentDetails';

export default async function TeacherStudentEditPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const opts = await loadTeacherFormOptions(supabase, me.profile.id);
  const [{ data: student }, { data: details, error }, { data: enrollments }] = await Promise.all([
    supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name, username, gender)').eq('id', id).maybeSingle(),
    supabase.rpc('get_student_details', { p_student: id }),
    supabase.from('enrollments').select('circle_id, program, course_program_id').eq('student_id', id).eq('status', 'active'),
  ]);
  if (!student || error) notFound();
  // تسجيله في حلقة من حلقات هذا المعلم؛ وإلا فليس من طلابه
  const en = (enrollments ?? []).find((e) => opts.circles.some((c) => c.id === e.circle_id));
  if (!en) notFound();
  const d = details as StudentDetailsData;
  const p = student.profiles as unknown as { full_name: string; username: string | null; gender: string | null };

  return (
    <>
      <PageHeader title={`تعديل: ${p.full_name}`} />
      <TeacherStudentForm
        {...opts}
        student={{
          id,
          full_name: p.full_name,
          gender: p.gender,
          login: p.username,
          circle: opts.circles.find((c) => c.id === en.circle_id) ?? null,
          program: en.program as string | null,
          course_program: en.course_program_id as string | null,
          whatsapp_hint: d.whatsapp ? d.whatsapp.replace(/^[+]/, '00') : d.whatsapp_last4 ? `••••${d.whatsapp_last4}` : null,
          guardian_hint: d.guardian_phone ? d.guardian_phone.replace(/^[+]/, '00') : d.guardian_phone_last4 ? `••••${d.guardian_phone_last4}` : null,
          plan_pages: d.month_plan ? String(Math.round((d.month_plan / 4) * 100) / 100) : '',
        }}
      />
    </>
  );
}
