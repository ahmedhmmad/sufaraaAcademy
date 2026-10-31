import Link from 'next/link';
import { notFound } from 'next/navigation';
import { AccountActions } from '@/components/AccountActions';
import { Icon } from '@/components/icons';
import { Badge, Card, Empty, Table, td } from '@/components/ui';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { checkedAll } from '@/lib/server/query';
import { readNationalId } from '@/lib/server/national-id';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { FigmaStaffHero } from './FigmaStaffHero';
import { FigmaStaffEdit, type StaffEditValues } from '@/components/FigmaStaffEdit';
import { UUID_RE } from '@/lib/uuid';
import { AssignToCircle } from '../../circles/[id]/Members';
import { CorrectAttendance } from '../../attendance/CorrectAttendance';
import { type DayRow, daysOfMonth, Kpi, MonthBar, monthOf, pct, pctLabel, STATUS_AR } from '../../attendance/parts';

interface Profile {
  id: string;
  full_name: string;
  username: string | null;
  phone: string | null;
  email: string | null;
  gender: string | null;
  active: boolean;
}

interface StaffDetails {
  national_id: string | null;
  /** القارئ يرى رقم الهوية كاملاً (وإلا فهو مقنَّع) */
  pii?: boolean;
  /** محفوظ مشفراً (D82): الكامل يُفك في الخادم */
  national_id_encrypted?: boolean;
  marital_status: string | null;
  residence: string | null;
  qualification: string | null;
  ijaza: string | null;
  memorized: string | null;
  is_muthbit: boolean | null;
  monthly_reward: string | null;
  whatsapp: string | null;
  specialization: string | null;
  work_start: string | null;
  work_end: string | null;
  annual_leave_days: number | null;
  used_leave_days: number | null;
  quran_memorized_parts: number | null;
  quran_mastered_parts: number | null;
  full_quran_mastered: boolean | null;
  quran_level_notes: string | null;
  quran_level_updated_at: string | null;
  tajweed_courses: { courseName: string; issuer: string | null }[] | null;
  quran_ijazat: { title: string; sanad: string | null }[] | null;
  job_roles: string[] | null;
}

function staffEditValues(p: Profile & { birth_date?: string | null }, d: StaffDetails | null): StaffEditValues {
  return {
    full_name: p.full_name,
    phone: p.phone,
    birth_date: p.birth_date ?? null,
    whatsapp: d?.whatsapp ?? null,
    national_id: d?.national_id ?? null,
    national_id_full: d?.pii ?? false,
    marital_status: d?.marital_status ?? null,
    residence: d?.residence ?? null,
    qualification: d?.qualification ?? null,
    specialization: d?.specialization ?? null,
    work_start: d?.work_start ?? null,
    work_end: d?.work_end ?? null,
    annual_leave_days: d?.annual_leave_days ?? null,
    used_leave_days: d?.used_leave_days ?? null,
    quran_memorized_parts: d?.quran_memorized_parts ?? null,
    quran_mastered_parts: d?.quran_mastered_parts ?? null,
    full_quran_mastered: d?.full_quran_mastered ?? false,
    quran_level_updated_at: d?.quran_level_updated_at ?? null,
    quran_level_notes: d?.quran_level_notes ?? null,
    tajweed_courses: d?.tajweed_courses ?? [],
    quran_ijazat: d?.quran_ijazat ?? [],
    job_roles: d?.job_roles ?? [],
    ijaza: d?.ijaza ?? null,
    memorized: d?.memorized ?? null,
    is_muthbit: d?.is_muthbit ?? null,
    monthly_reward: d?.monthly_reward ?? null,
  };
}


/** رقم الهوية كاملاً لمن يحق له (D82): مشفر خارج القاعدة، فيُفك في الخادم. إن تعذّر (مفتاح غير مضبوط) يبقى المقنَّع. */
async function withFullNationalId<T extends { national_id: string | null; pii?: boolean; national_id_encrypted?: boolean }>(
  supabase: Parameters<typeof readNationalId>[0],
  actorId: string,
  personId: string,
  d: T | null,
): Promise<T | null> {
  if (!d || !d.pii || !d.national_id_encrypted) return d;
  try {
    return { ...d, national_id: await readNationalId(supabase, actorId, personId) };
  } catch (e) {
    console.error('[national-id] تعذّر فك رقم الهوية', e instanceof Error ? e.message : e);
    return d;
  }
}

export default async function StaffMemberPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ m?: string }> }) {
  const { id } = await params;
  const sp = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me, user } = await requireSession();
  const month = monthOf(sp.m);
  const monthDays = daysOfMonth(month);
  const from = month.first;
  const to = monthDays[monthDays.length - 1] ?? month.first;

  const [{ data: profile }, { data: memberships }, { data: globals }, { data: circleRows }] = await checkedAll([
    supabase.from('profiles').select('id, full_name, username, phone, email, gender, active, birth_date').eq('id', id).maybeSingle(),
    supabase.from('center_memberships').select('center_id, role, active, centers(id, name)').eq('user_id', id),
    supabase.from('user_global_roles').select('role').eq('user_id', id),
    supabase.from('circle_teachers').select('kind, circles(id, name, type, center_id, centers(name))').eq('user_id', id).is('valid_to', null),
  ]);
  const p = profile as Profile | null;
  if (!p) notFound();

  const teacherMembership = (memberships ?? []).find((m) => m.role === 'teacher' && m.active);
  const circles = (circleRows ?? [])
    .map((r) => ({ kind: r.kind as string, c: r.circles as unknown as { id: string; name: string; type: string; centers: { name: string } | null } | null }))
    .filter((x) => x.c);
  const circleIds = circles.map((x) => x.c!.id);

  // الحضور (للمعلم فقط) والأعمال والطلاب
  let days: DayRow[] = [];
  let attendanceVisible = false;
  if (teacherMembership && monthDays.length) {
    const res = await supabase.rpc('list_teacher_attendance', { p_user: id, p_from: from, p_to: to });
    if (!res.error) {
      attendanceVisible = true;
      days = (res.data as DayRow[]).slice().reverse();
    } else if (res.error.message !== 'forbidden') throw new Error(res.error.message);
  }
  // حلقات ودورات مراكزه التي لم يُسند إليها بعد (للإسناد من صفحته)
  const centerIds = [...new Set((memberships ?? []).filter((m) => m.role === 'teacher' && m.active).map((m) => m.center_id as string))];
  const assignable =
    teacherMembership && can(me, 'circles.manage')
      ? ((
          await supabase.from('circles').select('id, name, type, center_id, centers(name)').in('center_id', centerIds).eq('active', true).order('name')
        ).data ?? [])
          .filter((c) => !circleIds.includes(c.id))
          .map((c) => ({ id: c.id, name: c.name, type: c.type, center: (c.centers as unknown as { name: string } | null)?.name ?? '' }))
      : [];
  const detailsRes = await supabase.rpc('get_staff_details', { p_user: id });
  const details = await withFullNationalId(supabase, user.id, id, detailsRes.error ? null : (detailsRes.data as StaffDetails | null));
  const since = new Date(Date.now() - 29 * 86_400_000).toISOString().slice(0, 10);
  const [{ data: work }, { data: roster }] = circleIds.length
    ? await checkedAll([
        supabase.from('student_work').select('kind, quarters').eq('teacher_id', id).is('voided_at', null).gte('work_date', since).limit(5000),
        supabase
          .from('enrollments')
          .select('circle_id, students(id, profiles!students_profile_id_fkey(full_name))')
          .in('circle_id', circleIds)
          .eq('status', 'active'),
      ])
    : [{ data: [] as { kind: string; quarters: number }[] }, { data: [] as { circle_id: string; students: unknown }[] }];

  const sumQ = (kind: string) => (work ?? []).filter((w) => w.kind === kind).reduce((n, w) => n + w.quarters, 0);
  const n = (st: DayRow['status']) => days.filter((d) => d.status === st).length;
  const decided = n('present') + n('excused') + n('absent') + n('unrecorded');
  const rate = pct(n('present') + n('excused'), decided);
  const canCorrect = teacherMembership ? can(me, 'teacher_attendance.correct', teacherMembership.center_id) : false;
  const roleLabels = [...(globals ?? []).map((g) => g.role), ...(memberships ?? []).filter((m) => m.active).map((m) => m.role)];

  const figma = (await getTemplate()) === 'figma';
  const heroRoles = [...new Set(roleLabels)].map((r) => ({ key: r, label: ROLE_LABELS_AR[r] ?? r }));
  const heroCenters = (memberships ?? []).filter((m) => m.active).map((m) => ({ id: m.center_id as string, name: (m.centers as unknown as { name: string } | null)?.name ?? '—' }));
  return (
    <div className="space-y-6">
      {figma ? (
        <FigmaStaffHero
          name={p.full_name}
          initials={p.full_name.trim().split(/s+/).slice(0, 2).map((x) => x[0]).join('')}
          login={p.username}
          phone={p.phone}
          email={p.email}
          roles={heroRoles}
          centers={heroCenters}
          active={p.active}
          canReset={can(me, 'staff.reset_password')}
          canToggle={can(me, 'users.disable')}
          isSelf={p.id === me.profile.id}
          userId={p.id}
        />
      ) : null}
      {figma ? (
        <section id="staff-details" className="card">
          <h2 className="mb-3 text-base font-extrabold text-[#0f2352]">بيانات العضو</h2>
          <FigmaStaffEdit
            userId={p.id}
            canManage={can(me, 'staff.manage')}
            values={staffEditValues(p, details)}
          />
        </section>
      ) : null}
      <section className={figma ? 'hidden' : 'relative overflow-hidden rounded-2xl border border-line bg-white p-6 shadow-card'}>
        <div className="relative flex flex-col gap-5 lg:flex-row lg:items-center lg:justify-between">
          <div className="flex items-start gap-4">
            <span className="flex h-20 w-20 shrink-0 items-center justify-center rounded-2xl ui-avatar bg-navy-gradient text-4xl font-extrabold text-gold-300 shadow-md">{p.full_name.trim().charAt(0)}</span>
            <div className="min-w-0">
              <h1 className="text-2xl font-extrabold text-primary-container sm:text-3xl">{p.full_name}</h1>
              <div className="mt-2 flex flex-wrap gap-2">
                {[...new Set(roleLabels)].map((r) => (
                  <Badge key={r} tone={r === 'center_supervisor' ? 'gold' : 'navy'}>
                    {ROLE_LABELS_AR[r] ?? r}
                  </Badge>
                ))}
              </div>
              <div className="mt-3 flex flex-wrap gap-x-4 gap-y-1 text-sm text-ink-muted">
                {(memberships ?? []).filter((m) => m.active).map((m) => {
                  const c = m.centers as unknown as { id: string; name: string } | null;
                  return c ? (
                    <Link key={`${m.center_id}-${m.role}`} href={`/centers/${c.id}`} className="inline-flex items-center gap-1.5 font-bold text-primary-container hover:underline">
                      {Icon.pin('h-4 w-4 text-gold-600')} {c.name}
                    </Link>
                  ) : null;
                })}
                {p.username ? <span dir="ltr" className="font-mono text-xs">@{p.username}</span> : null}
                {p.phone ? <span dir="ltr" className="tabular-nums">{p.phone}</span> : null}
                {p.email ? <span dir="ltr">{p.email}</span> : null}
              </div>
            </div>
          </div>
          <Link href="/staff" className="inline-flex h-10 items-center gap-2 self-start rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container hover:bg-navy-50">
            كل الطاقم
          </Link>
        </div>
      </section>

      {teacherMembership ? (
        <div className="grid grid-cols-2 gap-4 xl:grid-cols-4">
          <Kpi label="نسبة الحضور" value={attendanceVisible ? pctLabel(n('present') + n('excused'), decided) : '—'} tone={rate === null ? 'text-ink-muted' : rate >= 90 ? 'text-ok-fg' : rate >= 75 ? 'text-warn-fg' : 'text-bad-fg'} hint={month.label} />
          <Kpi label="أيام الغياب" value={attendanceVisible ? n('absent') : '—'} tone="text-bad-fg" />
          <Kpi label="حفظ مرصود (30 يوماً)" value={formatQuarters(sumQ('new_memorization'))} />
          <Kpi label="مراجعة مرصودة (30 يوماً)" value={formatQuarters(sumQ('review'))} />
        </div>
      ) : null}

      <div className="grid gap-6 xl:grid-cols-3">
        <div className="space-y-6 xl:col-span-2">
          {teacherMembership && attendanceVisible ? (
            <Card title={`حضور ${month.label}`}>
              <div className="mb-4">
                <MonthBar month={month} base={`/staff/${id}`} keep={{}} />
              </div>
              {days.length ? (
                <Table head={['التاريخ', 'الحالة', canCorrect ? 'تصحيح إداري' : '']}>
                  {days.map((r) => {
                    const st = STATUS_AR[r.status];
                    return (
                      <tr key={r.date}>
                        <td className={`${td} tabular-nums`}>{r.date}</td>
                        <td className={td}>
                          <Badge tone={st.tone}>{st.label}</Badge>
                          {r.derived_absence ? <span className="ms-2 text-xs text-slate-500">مشتق: يوم مجدول بلا إقرار</span> : null}
                        </td>
                        <td className={td}>{canCorrect && r.status !== 'not_due' ? <CorrectAttendance teacherId={id} centerId={teacherMembership.center_id} date={r.date} /> : null}</td>
                      </tr>
                    );
                  })}
                </Table>
              ) : (
                <Empty>لا أيام في هذا الشهر.</Empty>
              )}
            </Card>
          ) : null}
        </div>

        <div className="space-y-6">
          {p.id !== me.profile.id && (can(me, 'staff.reset_password') || can(me, 'users.disable')) ? (
            <Card title="إدارة الحساب">
              <AccountActions userId={p.id} login={p.username ?? p.email ?? ''} active={p.active} canReset={can(me, 'staff.reset_password')} canToggle={can(me, 'users.disable')} />
            </Card>
          ) : null}
          {details ? (
            <Card title="بيانات المعلم">
              <dl className="space-y-2 text-sm">
                {(
                  [
                    ['رقم الهوية', details.national_id],
                    ['الحالة الاجتماعية', details.marital_status],
                    ['الإقامة', details.residence],
                    ['المؤهل العلمي', details.qualification],
                    ['المحفوظ', details.memorized],
                    ['مثبّت للقرآن', details.is_muthbit === null ? null : details.is_muthbit ? 'نعم' : 'لا'],
                    ['المكافأة الشهرية', details.monthly_reward],
                  ] as [string, string | null][]
                ).map(([k, v]) => (
                  <div key={k} className="flex justify-between gap-3">
                    <dt className="shrink-0 text-ink-muted">{k}</dt>
                    <dd className="font-bold">{k === 'رقم الهوية' && v ? <span dir="ltr" className="tabular-nums">{v}</span> : (v ?? '—')}</dd>
                  </div>
                ))}
                {details.ijaza ? (
                  <div>
                    <dt className="mb-1 text-ink-muted">الإجازات والدورات</dt>
                    <dd className="whitespace-pre-line text-ink">{details.ijaza}</dd>
                  </div>
                ) : null}
              </dl>
            </Card>
          ) : null}
          {teacherMembership && can(me, 'circles.manage') ? (
            <Card title="إسناد إلى حلقة أو دورة">
              <AssignToCircle userId={id} circles={assignable} />
            </Card>
          ) : null}
          <Card title="حلقاته">
            {circles.length ? (
              <ul className="space-y-2">
                {circles.map(({ kind, c }) => (
                  <li key={c!.id} className="flex items-center justify-between gap-2">
                    <Link href={`/circles/${c!.id}`} className="font-bold text-primary-container hover:underline">
                      {c!.name}
                    </Link>
                    <span className="flex items-center gap-1.5 text-xs text-ink-muted">
                      {c!.type === 'hifz' ? 'تحفيظ' : 'دورة'}
                      {kind === 'main' ? <Badge tone="gold">رئيسي</Badge> : <Badge tone="gray">مساعد</Badge>}
                    </span>
                  </li>
                ))}
              </ul>
            ) : (
              <Empty>لا حلقات مسندة.</Empty>
            )}
          </Card>
          {circles.length ? (
            <Card title="طلابه">
              {(roster ?? []).length ? (
                <ul className="space-y-1.5 text-sm">
                  {(roster ?? []).map((e, i) => {
                    const s = e.students as unknown as { id: string; profiles: { full_name: string } | null } | null;
                    return s ? (
                      <li key={`${s.id}-${i}`}>
                        <Link href={`/students/${s.id}`} className="font-bold text-primary-container hover:underline">
                          {s.profiles?.full_name ?? '—'}
                        </Link>
                      </li>
                    ) : null;
                  })}
                </ul>
              ) : (
                <Empty>لا طلاب مسجَّلون.</Empty>
              )}
            </Card>
          ) : null}
        </div>
      </div>
    </div>
  );
}
