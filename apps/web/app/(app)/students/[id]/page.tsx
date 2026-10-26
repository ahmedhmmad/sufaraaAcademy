import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { EndEnrollment } from '@/app/(app)/circles/[id]/Ends';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { GENDER, GUARDIAN_RELATION, STUDENT_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { ProgressSummary, type AttendanceSummary, type ProgressData } from './ProgressSummary';
import { EnrollInCircle, GuardianCreate, ResetPassword, SetPrimaryGuardian, StatusForm, UnlinkGuardian } from './StudentForms';

export default async function StudentPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data: student } = await supabase
    .from('students')
    .select('*, centers(name), profiles!students_profile_id_fkey(id, full_name, username, gender, birth_date)')
    .eq('id', id)
    .maybeSingle().throwOnError();
  if (!student) notFound();

  const centerId = student.home_center_id as string;
  const profile = student.profiles as unknown as { id: string; full_name: string; username: string | null; gender: string | null; birth_date: string | null };

  const [{ data: enrollments }, { data: guardians }, { data: openCircles }] = await checkedAll([
    supabase
      .from('enrollments')
      .select('id, status, version, start_date, end_date, circles(id, name, type)')
      .eq('student_id', id)
      .order('start_date', { ascending: false }),
    supabase.from('guardian_students').select('guardian_id, relation, is_primary, profiles(full_name, phone)').eq('student_id', id),
    can(me, 'enrollments.manage', centerId)
      ? supabase.from('circles').select('id, name').eq('center_id', centerId).eq('active', true).order('name')
      : Promise.resolve({ data: [] as { id: string; name: string }[] }),
  ]);

  const activeIds = new Set((enrollments ?? []).filter((e) => e.status === 'active').map((e) => (e.circles as unknown as { id: string } | null)?.id));
  const circleOptions = (openCircles ?? []).filter((c) => !activeIds.has(c.id));
  const { data: progress, error: progressError } = await supabase.rpc('get_student_progress', { p_student: id });
  if (progressError && progressError.message !== 'forbidden') throw new Error(progressError.message);
  const { data: attendance, error: attendanceError } = await supabase.rpc('get_student_attendance_summary', { p_student: id });
  if (attendanceError && attendanceError.message !== 'forbidden') throw new Error(attendanceError.message);
  const st = STUDENT_STATUS[student.status]!;
  const canManage = can(me, 'students.manage', centerId);

  return (
    <>
      <PageHeader
        title={profile.full_name}
        subtitle={`${(student.centers as unknown as { name: string } | null)?.name ?? ''} · انضم في ${student.joined_at}`}
        actions={
          <Link href="/students" className="text-sm text-navy underline-offset-2 hover:underline">
            كل الطلاب
          </Link>
        }
      />
      <div className="space-y-5">
        <Card title="البيانات">
          <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1.5 text-sm sm:grid-cols-[auto_1fr_auto_1fr]">
            <dt className="text-slate-500">اسم الدخول</dt>
            <dd dir="ltr" className="text-left font-mono text-xs">{profile.username}</dd>
            <dt className="text-slate-500">الحالة</dt>
            <dd><Badge tone={st.tone}>{st.label}</Badge></dd>
            <dt className="text-slate-500">الجنس</dt>
            <dd>{profile.gender ? GENDER[profile.gender] : '—'}</dd>
            <dt className="text-slate-500">تاريخ الميلاد</dt>
            <dd className="tabular-nums">{profile.birth_date ?? '—'}</dd>
          </dl>
          {canManage ? (
            <div className="mt-4 space-y-3 border-t border-slate-100 pt-4">
              <StatusForm studentId={id} status={student.status} version={student.version} />
            </div>
          ) : null}
          {profile.username ? (
            <div className="mt-4 border-t border-slate-100 pt-4">
              <ResetPassword profileId={profile.id} login={profile.username} />
            </div>
          ) : null}
        </Card>

        {progress ? (
          <Card title="التقدم">
            <ProgressSummary data={progress as ProgressData} attendance={attendance as AttendanceSummary | null} />
          </Card>
        ) : null}

        <Card title="التسجيل في الحلقات">
          {enrollments?.length ? (
            <Table head={['الحلقة', 'من', 'إلى', 'الحالة', '']}>
              {enrollments.map((e) => {
                const c = e.circles as unknown as { id: string; name: string; type: string } | null;
                return (
                  <tr key={e.id}>
                    <td className={td}>
                      {c ? (
                        <Link href={`/circles/${c.id}`} className="text-navy hover:underline">
                          {c.name}
                        </Link>
                      ) : '—'}
                    </td>
                    <td className={`${td} tabular-nums`}>{e.start_date}</td>
                    <td className={`${td} tabular-nums`}>{e.end_date ?? '—'}</td>
                    <td className={td}>
                      <Badge tone={e.status === 'active' ? 'green' : 'gray'}>{e.status === 'active' ? 'قائم' : e.status === 'ended' ? 'منتهٍ' : 'منقول'}</Badge>
                    </td>
                    <td className={td}>
                      {e.status === 'active' && can(me, 'enrollments.manage', centerId) ? <EndEnrollment enrollmentId={e.id} version={e.version} /> : null}
                    </td>
                  </tr>
                );
              })}
            </Table>
          ) : (
            <Empty>غير مسجَّل في أي حلقة.</Empty>
          )}
          {can(me, 'enrollments.manage', centerId) && student.status === 'active' ? (
            <div className="mt-4">
              <EnrollInCircle studentId={id} circles={circleOptions} />
            </div>
          ) : null}
        </Card>

        <Card title="أولياء الأمور">
          {guardians?.length ? (
            <ul className="mb-3 divide-y divide-slate-100 text-sm">
              {guardians.map((g) => {
                const p = g.profiles as unknown as { full_name: string; phone: string | null } | null;
                return (
                  <li key={g.guardian_id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                    <span>
                      {p?.full_name ?? '—'}{' '}
                      <span dir="ltr" className="font-mono text-xs text-slate-500">{p?.phone}</span>{' '}
                      <Badge tone={g.is_primary ? 'gold' : 'gray'}>{g.is_primary ? 'الأساسي' : GUARDIAN_RELATION[g.relation]}</Badge>
                    </span>
                    {can(me, 'guardians.link', centerId) ? (
                      <span className="flex gap-1.5">
                        {g.is_primary ? null : <SetPrimaryGuardian guardianId={g.guardian_id} studentId={id} relation={g.relation} />}
                        <UnlinkGuardian guardianId={g.guardian_id} studentId={id} />
                      </span>
                    ) : null}
                  </li>
                );
              })}
            </ul>
          ) : (
            <p className="mb-3 text-sm text-slate-500">لم يُربط ولي أمر بعد.</p>
          )}
          {can(me, 'users.create_guardian', centerId) && can(me, 'guardians.link', centerId) ? <GuardianCreate studentId={id} centerId={centerId} /> : null}
        </Card>
      </div>
    </>
  );
}
