import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { DELIVERY_MODE, WEEKDAY_AR } from '@/lib/labels';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { CircleDetailsForm, CircleEditForm, CourseForm, type CircleRow, type CourseRow } from './CircleForms';
import { CircleTypeSwitch } from './CircleTypeSwitch';
import { AssignTeacher, EnrollMany } from './Members';
import { EndEnrollment, EndTeacher } from './Ends';
import { ScheduleForm } from './ScheduleForm';

interface Named {
  full_name: string;
  username: string | null;
}

export default async function CirclePage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data: circle } = await supabase.from('circles').select('*, centers(name)').eq('id', id).maybeSingle().throwOnError();
  if (!circle) notFound();

  const centerId = circle.center_id as string;
  const [{ data: teachers }, { data: course }, { data: enrollments }] = await checkedAll([
    supabase.from('circle_teachers').select('user_id, kind, valid_from, profiles(full_name)').eq('circle_id', id).is('valid_to', null).order('kind'),
    supabase.from('courses').select('*').eq('circle_id', id).maybeSingle(),
    supabase
      .from('enrollments')
      .select('id, version, start_date, students(id, profiles!students_profile_id_fkey(full_name, username))')
      .eq('circle_id', id)
      .eq('status', 'active')
      .order('start_date'),
  ]);

  const { data: slots } = await supabase.from('circle_schedule_slots').select('weekday').eq('circle_id', id).is('valid_to', null).throwOnError();
  const weekdays = (slots ?? []).map((s) => s.weekday as number);
  const canWork = can(me, 'recitation.write', centerId) || me.memberships.some((m) => m.role === 'teacher' && m.center_id === centerId);
  const manage = can(me, 'circles.manage', centerId);
  const canEnroll = can(me, 'enrollments.manage', centerId);

  // خيارات الإسناد والتسجيل (تظهر لمن يملك الصلاحية فقط)
  const [{ data: centerTeachers }, { data: centerStudents }] = await checkedAll([
    manage
      ? supabase.from('center_memberships').select('user_id, profiles(full_name)').eq('center_id', centerId).eq('role', 'teacher').eq('active', true)
      : Promise.resolve({ data: [] as { user_id: string; profiles: unknown }[] }),
    canEnroll
      ? supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('home_center_id', centerId).eq('status', 'active')
      : Promise.resolve({ data: [] as { id: string; profiles: unknown }[] }),
  ]);

  const assigned = new Set((teachers ?? []).map((t) => t.user_id));
  const teacherOptions = (centerTeachers ?? [])
    .filter((t) => !assigned.has(t.user_id))
    .map((t) => ({ user_id: t.user_id, name: (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
  const enrolledStudents = new Set((enrollments ?? []).map((e) => (e.students as unknown as { id: string } | null)?.id));
  const studentOptions = (centerStudents ?? [])
    .filter((s) => !enrolledStudents.has(s.id))
    .map((s) => ({ id: s.id, name: (s.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));

  const row = circle as unknown as CircleRow & { centers: { name: string } | null };

  return (
    <>
      <PageHeader
        title={row.name}
        subtitle={`${row.centers?.name ?? ''} · ${row.type === 'hifz' ? 'حلقة تحفيظ' : 'دورة'}`}
        actions={
          <>
            {canWork ? (
              <Link href={`/circles/${id}/day`} className="rounded-lg bg-navy px-3 py-1.5 text-sm text-white hover:bg-navy-700">
                أعمال اليوم
              </Link>
            ) : null}
            <Link href={`/circles?center=${centerId}`} className="text-sm text-navy underline-offset-2 hover:underline">
              حلقات المركز
            </Link>
          </>
        }
      />
      <div className="space-y-5">
        <Card title="تفاصيل الانعقاد" action={<Badge tone={DELIVERY_MODE[circle.delivery_mode]?.tone ?? 'gray'}>{DELIVERY_MODE[circle.delivery_mode]?.label ?? circle.delivery_mode}</Badge>}>
          {manage ? (
            <CircleDetailsForm circle={circle as never} />
          ) : (
            <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
              {[
                ['المكان', circle.location],
                ['الفئة العمرية', circle.age_group],
                ['المنهج', circle.curriculum],
                ['موعد الانعقاد', circle.schedule_note],
                ['المشرف', circle.supervisor_name],
              ].map(([k, v]) => (
                <div key={k as string} className="flex justify-between gap-3">
                  <dt className="text-ink-muted">{k}</dt>
                  <dd className="font-bold">{(v as string | null) ?? '—'}</dd>
                </div>
              ))}
              {circle.meeting_link ? (
                <div className="flex justify-between gap-3 sm:col-span-2">
                  <dt className="text-ink-muted">رابط اللقاء</dt>
                  <dd dir="ltr">
                    <a href={circle.meeting_link} target="_blank" rel="noreferrer noopener" className="font-bold text-primary-container hover:underline">
                      {circle.meeting_link}
                    </a>
                  </dd>
                </div>
              ) : null}
            </dl>
          )}
        </Card>
        {manage ? (
          <Card title="بيانات الحلقة" action={<CircleTypeSwitch circleId={id} type={row.type} />}>
            <CircleEditForm circle={row} />
          </Card>
        ) : null}

        <Card title="المعلمون">
          {teachers?.length ? (
            <ul className="mb-3 divide-y divide-slate-100 text-sm">
              {teachers.map((t) => (
                <li key={t.user_id} className="flex items-center justify-between py-2">
                  <span>
                    {(t.profiles as unknown as { full_name: string } | null)?.full_name}{' '}
                    <Badge tone={t.kind === 'main' ? 'gold' : 'gray'}>{t.kind === 'main' ? 'رئيسي' : 'مساعد'}</Badge>
                  </span>
                  {manage ? <EndTeacher circleId={id} userId={t.user_id} /> : null}
                </li>
              ))}
            </ul>
          ) : (
            <p className="mb-3 text-sm text-slate-500">لم يُعيَّن معلم بعد.</p>
          )}
          {manage ? (
            <div className="mt-4 border-t border-line-soft pt-4">
              <AssignTeacher circleId={id} teachers={teacherOptions.map((t) => ({ id: t.user_id, name: t.name }))} />
            </div>
          ) : null}
        </Card>

        <Card title="جدول الحلقة">
          {manage ? (
            <ScheduleForm circleId={id} weekdays={weekdays} />
          ) : weekdays.length ? (
            <p className="text-sm">{[6, 7, 1, 2, 3, 4, 5].filter((d) => weekdays.includes(d)).map((d) => WEEKDAY_AR[d]).join('، ')}</p>
          ) : (
            <p className="text-sm text-slate-500">لم يُحدَّد جدول بعد.</p>
          )}
        </Card>

        {row.type === 'course' ? (
          <Card title="الدورة">
            {manage || can(me, 'courses.manage', centerId) ? (
              <CourseForm circleId={id} course={course as CourseRow | null} />
            ) : course ? (
              <p className="text-sm">{course.title}</p>
            ) : (
              <Empty>لم تُنشأ دورة بعد.</Empty>
            )}
          </Card>
        ) : null}

        <Card title={`الطلاب المسجلون (${enrollments?.length ?? 0}${row.capacity ? ` من ${row.capacity}` : ''})`}>
          {enrollments?.length ? (
            <Table head={['الطالب', 'منذ', '']}>
              {enrollments.map((e) => {
                const s = e.students as unknown as { id: string; profiles: Named | null } | null;
                return (
                  <tr key={e.id}>
                    <td className={td}>
                      {s ? (
                        <Link href={`/students/${s.id}`} className="text-navy hover:underline">
                          {s.profiles?.full_name}
                        </Link>
                      ) : (
                        '—'
                      )}
                    </td>
                    <td className={`${td} tabular-nums`}>{e.start_date}</td>
                    <td className={td}>{canEnroll ? <EndEnrollment enrollmentId={e.id} version={e.version} /> : null}</td>
                  </tr>
                );
              })}
            </Table>
          ) : (
            <Empty>لا طلاب مسجلون.</Empty>
          )}
          {canEnroll ? (
            <div className="mt-4">
              <EnrollMany circleId={id} students={studentOptions} capacityLeft={row.capacity ? Math.max(0, row.capacity - (enrollments?.length ?? 0)) : null} />
            </div>
          ) : null}
        </Card>
      </div>
    </>
  );
}
