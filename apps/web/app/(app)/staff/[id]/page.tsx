import { getTeachingKinds } from '@/lib/server/teaching-kinds';
import { TeachingKindsForm } from './TeachingKindsForm';
import { circleLabel } from '@/lib/circle-label';
import { kindStripe } from '@/components/CircleKind';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { AccountActions } from '@/components/AccountActions';
import { ChangeUsername } from '@/components/ChangeUsername';
import { GlobalRoles } from '@/components/GlobalRoles';
import { AddToCenter } from '@/components/AddToCenter';
import { RemoveStaffFromCenter, TransferStaff } from '@/components/TransferForms';
import { Badge, Card, Empty, Table, td } from '@/components/ui';
import { getRoleTitles } from '@/lib/server/role-titles';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { checkedAll } from '@/lib/server/query';
import { readNationalId } from '@/lib/server/national-id';
import { requireSession } from '@/lib/server/session';
import { AuditLink } from '@/components/AuditLink';
import { EntityHero, Kpi, Section, TabBar } from '@/components/PageKit';
import { FigmaStaffEdit, type StaffEditValues } from '@/components/FigmaStaffEdit';
import { HonorificField } from '@/components/HonorificField';
import { UUID_RE } from '@/lib/uuid';
import { AssignToCircle } from '../../circles/[id]/Members';
import { CorrectAttendance } from '../../attendance/CorrectAttendance';
import { type DayRow, daysOfMonth, MonthBar, monthOf, pct, pctLabel, STATUS_AR } from '../../attendance/parts';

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

const TABS = [
  ['circles', 'الحلقات والطلاب'],
  ['attendance', 'الحضور'],
  ['info', 'البيانات والحساب'],
] as const;

/** صفحة عضو الطاقم (إعادة هيكلة بطلب المالك، spec/32): ترويسة، ومؤشرات للمعلم، وتبويبات؛ البيانات للقراءة والتعديل مطويّ. */
export default async function StaffMemberPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ m?: string; tab?: string }> }) {
  const { id } = await params;
  const sp = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me, user } = await requireSession();
  const RT = await getRoleTitles(supabase);
  const month = monthOf(sp.m);
  const monthDays = daysOfMonth(month);
  const from = month.first;
  const to = monthDays[monthDays.length - 1] ?? month.first;

  const [{ data: profile }, { data: memberships }, { data: globals }, { data: circleRows }] = await checkedAll([
    supabase.from('profiles').select('id, full_name, username, phone, email, gender, active, birth_date, honorific').eq('id', id).maybeSingle(),
    supabase.from('center_memberships').select('center_id, role, active, centers(id, name)').eq('user_id', id),
    supabase.from('user_global_roles').select('role').eq('user_id', id),
    supabase.from('circle_teachers').select('kind, circles(id, name, group_note, type, center_id, centers(name))').eq('user_id', id).is('valid_to', null),
  ]);
  const p = profile as Profile | null;
  if (!p) notFound();

  const teacherMembership = (memberships ?? []).find((m) => m.role === 'teacher' && m.active);
  const teachingKinds = teacherMembership ? await getTeachingKinds(supabase, id) : [];
  const circles = (circleRows ?? [])
    .map((r) => ({ kind: r.kind as string, c: r.circles as unknown as { id: string; name: string; group_note: string | null; type: string; centers: { name: string } | null } | null }))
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
          await supabase.from('circles').select('id, name, group_note, type, center_id, centers(name)').in('center_id', centerIds).eq('active', true).order('name')
        ).data ?? [])
          .filter((c) => !circleIds.includes(c.id))
          .map((c) => ({ id: c.id, name: circleLabel(c.name, c.group_note), type: c.type, center: (c.centers as unknown as { name: string } | null)?.name ?? '' }))
      : [];
  const detailsRes = await supabase.rpc('get_staff_details', { p_user: id });
  const details = await withFullNationalId(supabase, user.id, id, detailsRes.error ? null : (detailsRes.data as StaffDetails | null));
  const cv = (await supabase.rpc('get_staff_cv', { p_user: id })).data as { name: string } | null;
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

  const heroRoles = [...new Set(roleLabels)].map((r) => ({ key: r, label: RT[r] ?? r }));
  const heroCenters = (memberships ?? []).filter((m) => m.active).map((m) => ({ id: m.center_id as string, name: (m.centers as unknown as { name: string } | null)?.name ?? '—' }));
  const tabs = (teacherMembership ? TABS : TABS.filter(([k]) => k === 'info')) as readonly (readonly [string, string])[];
  const tab = tabs.some(([k]) => k === sp.tab) ? (sp.tab as string) : sp.m ? 'attendance' : tabs[0]![0];
  const rosterBy = new Map<string, { id: string; name: string }[]>();
  for (const e of roster ?? []) {
    const s = e.students as unknown as { id: string; profiles: { full_name: string } | null } | null;
    if (s) rosterBy.set(e.circle_id as string, [...(rosterBy.get(e.circle_id as string) ?? []), { id: s.id, name: s.profiles?.full_name ?? '—' }]);
  }
  const canEditDetails = can(me, 'staff.manage');
  const canTransfer = can(me, 'staff.transfer');
  const { data: activeCenters } = canTransfer || canEditDetails ? await supabase.from('centers').select('id, name').eq('active', true).order('name') : { data: [] as { id: string; name: string }[] };
  const transferFrom = [...new Map((memberships ?? []).filter((m) => m.active && (m.role === 'teacher' || m.role === 'staff')).map((m) => [m.center_id as string, { id: m.center_id as string, name: (m.centers as unknown as { name: string } | null)?.name ?? '—' }])).values()];
  const facts: [string, string | null][] = details
    ? [
        ['رقم الهوية', details.national_id],
        ['الحالة الاجتماعية', details.marital_status],
        ['الإقامة', details.residence],
        ['المؤهل العلمي', details.qualification],
        ['التخصص', details.specialization],
        ['المحفوظ من القرآن', details.quran_memorized_parts != null ? `${details.quran_memorized_parts} جزءاً` : details.memorized],
        ['المثبَّت', details.full_quran_mastered ? 'القرآن كاملاً' : details.quran_mastered_parts != null ? `${details.quran_mastered_parts} جزءاً` : details.is_muthbit === null ? null : details.is_muthbit ? 'نعم' : 'لا'],
        ['بداية العمل', details.work_start],
        ['واتساب', details.whatsapp],
        ['المكافأة الشهرية', details.monthly_reward],
      ]
    : [];

  return (
    <div className="space-y-6">
      <EntityHero
        back={{ href: '/staff', label: 'كل الطاقم' }}
        title={p.full_name}
        actions={can(me, 'audit.read') ? <AuditLink subject={id} show /> : undefined}
        avatar={p.full_name.trim().charAt(0)}
        meta={
          <>
            {heroCenters.map((c) => (
              <Link key={c.id} href={`/centers/${c.id}`} className="font-bold text-gold-300 hover:underline">{c.name}</Link>
            ))}
            {p.username ? <span dir="ltr" className="font-mono text-xs">@{p.username}</span> : null}
            {p.phone ? <span dir="ltr" className="tabular-nums">{p.phone.replace(/^\+/, '00')}</span> : null}
            {p.email ? <span dir="ltr">{p.email}</span> : null}
          </>
        }
        badges={
          <>
            {heroRoles.map((r) => (
              <Badge key={r.key} tone={r.key === 'center_supervisor' ? 'gold' : 'navy'}>{r.label}</Badge>
            ))}
            {!p.active ? <Badge tone="red">الحساب معطَّل</Badge> : null}
          </>
        }
      />

      {teacherMembership ? (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
          <Kpi label={`الحضور · ${month.label}`} value={attendanceVisible ? pctLabel(n('present') + n('excused'), decided) : '—'} hint={attendanceVisible ? `حاضر ${n('present')} · معذور ${n('excused')} · غائب ${n('absent')}` : undefined} icon="clock" accent={rate === null || rate >= 90 ? 'info' : 'gold'} />
          <Kpi label="الحلقات" value={circles.length} unit={`حلقة · ${(roster ?? []).length} طالب`} hint={circles.filter((x) => x.kind === 'main').length ? `رئيسي في ${circles.filter((x) => x.kind === 'main').length}` : 'لا حلقة رئيسية'} icon="students" accent="navy" />
          <Kpi label="حفظ طلابه (30 يوماً)" value={formatQuarters(sumQ('new_memorization'))} hint="ما رصده لطلابه من حفظ جديد" icon="book" accent="gold" />
          <Kpi label="مراجعة طلابه (30 يوماً)" value={formatQuarters(sumQ('review'))} hint="ما رصده لطلابه من مراجعة" icon="check" accent="green" />
        </div>
      ) : null}

      {tabs.length > 1 ? <TabBar base={`/staff/${id}`} tabs={tabs} current={tab} label="أقسام العضو" /> : null}

      {tab === 'circles' ? (
        <Section title="حلقاته وطلابه" subtitle="الحلقات المسندة إليه ومن فيها">
          {can(me, 'circles.manage') ? (
            <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
              <summary className="cursor-pointer text-sm font-bold text-navy">إسناد إلى حلقة أو دورة</summary>
              <div className="mt-3">
                <AssignToCircle userId={id} circles={assignable} />
              </div>
            </details>
          ) : null}
          {circles.length ? (
            <ul className="grid gap-3 md:grid-cols-2">
              {circles.map(({ kind, c }) => {
                const list = rosterBy.get(c!.id) ?? [];
                return (
                  <li key={c!.id} className={`rounded-2xl border border-line bg-white p-4 shadow-card ${kindStripe(c!.type)}`}>
                    <div className="flex items-start justify-between gap-2">
                      <div className="min-w-0">
                        <Link href={`/circles/${c!.id}`} className="block truncate text-base font-extrabold text-navy hover:underline">{circleLabel(c!.name, c!.group_note)}</Link>
                        <p className="text-xs text-ink-muted">{c!.type === 'hifz' ? 'حلقة تحفيظ' : 'دورة'}{c!.centers?.name ? ` · ${c!.centers.name}` : ''}</p>
                      </div>
                      <Badge tone={kind === 'main' ? 'gold' : 'gray'}>{kind === 'main' ? 'رئيسي' : 'مساعد'}</Badge>
                    </div>
                    {list.length ? (
                      <ul className="mt-3 flex flex-wrap gap-1.5">
                        {list.map((s) => (
                          <li key={s.id}>
                            <Link href={`/students/${s.id}`} className="inline-flex rounded-lg bg-navy-50 px-2.5 py-1 text-xs font-bold text-navy hover:bg-gold-soft">{s.name}</Link>
                          </li>
                        ))}
                      </ul>
                    ) : (
                      <p className="mt-3 text-xs text-ink-muted">لا طلاب مسجَّلون.</p>
                    )}
                  </li>
                );
              })}
            </ul>
          ) : (
            <Empty>لا حلقات مسندة.</Empty>
          )}
        </Section>
      ) : null}

      {tab === 'attendance' ? (
        <Section title={`حضور ${month.label}`} subtitle="إقراره اليومي، والغياب المشتق من الأيام المجدولة بلا إقرار">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="mb-4">
              <MonthBar month={month} base={`/staff/${id}`} keep={{ tab: 'attendance' }} />
            </div>
            {attendanceVisible && days.length ? (
              <Table head={['التاريخ', 'الحالة', canCorrect ? 'تصحيح إداري' : '']}>
                {days.map((r) => {
                  const st = STATUS_AR[r.status];
                  return (
                    <tr key={r.date}>
                      <td className={`${td} tabular-nums`}>{r.date}</td>
                      <td className={td}>
                        <Badge tone={st.tone}>{st.label}</Badge>
                        {r.derived_absence ? <span className="ms-2 text-xs text-ink-muted">مشتق: يوم مجدول بلا إقرار</span> : null}
                      </td>
                      <td className={td}>{canCorrect && r.status !== 'not_due' ? <CorrectAttendance teacherId={id} centerId={teacherMembership!.center_id} date={r.date} /> : null}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا أيام في هذا الشهر.</Empty>
            )}
          </div>
        </Section>
      ) : null}

      {tab === 'info' ? (
        <div className="grid gap-6 xl:grid-cols-[1fr_22rem]">
          <div className="space-y-6">
            {details ? (
              <Section title="بيانات العضو">
                <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
                  <dl className="grid gap-x-8 gap-y-3 text-sm md:grid-cols-2">
                    {facts.map(([k, v]) => (
                      <div key={k} className="flex flex-wrap gap-x-2">
                        <dt className="font-bold text-gold-700">{k} :</dt>
                        <dd className="font-bold text-navy" dir={k === 'رقم الهوية' || k === 'واتساب' ? 'ltr' : undefined}>{v || <span className="font-normal text-ink-muted">—</span>}</dd>
                      </div>
                    ))}
                  </dl>
                  <p className="mt-4 border-t border-line pt-3 text-sm">
                    <b className="text-gold-700">السيرة الذاتية :</b>{' '}
                    {cv ? <a href={`/api/v1/people/${id}/cv`} target="_blank" rel="noreferrer" className="break-all font-bold text-navy underline">{cv.name}</a> : <span className="text-ink-muted">لم تُرفع</span>}
                  </p>
                  {details.ijaza || details.tajweed_courses?.length || details.quran_ijazat?.length ? (
                    <div className="mt-4 border-t border-line pt-3 text-sm">
                      <div className="font-bold text-gold-700">الإجازات والدورات :</div>
                      <ul className="mt-1 list-inside list-disc text-navy">
                        {(details.quran_ijazat ?? []).map((x, i) => <li key={`i${i}`}>{x.title}{x.sanad ? ` (${x.sanad})` : ''}</li>)}
                        {(details.tajweed_courses ?? []).map((x, i) => <li key={`t${i}`}>{x.courseName}{x.issuer ? ` · ${x.issuer}` : ''}</li>)}
                      </ul>
                      {details.ijaza ? <p className="mt-1 whitespace-pre-line text-ink">{details.ijaza}</p> : null}
                    </div>
                  ) : null}
                </div>
              </Section>
            ) : null}
            {canEditDetails ? (
              <details className="rounded-2xl border border-line bg-white p-5 shadow-card">
                <summary className="cursor-pointer text-sm font-bold text-navy">تعديل بيانات العضو</summary>
                <div className="mt-4">
                  <FigmaStaffEdit userId={p.id} canManage values={staffEditValues(p, details)} />
                </div>
                <div className="mt-5 border-t border-line pt-4">
                  <p className="mb-2 text-sm font-bold text-gold-700">اللقب في التوقيع والرسميات :</p>
                  <HonorificField userId={p.id} initial={(p as { honorific?: string | null }).honorific ?? null} name={p.full_name} />
                </div>
              </details>
            ) : null}
          </div>
          <aside className="space-y-6">
            {teacherMembership ? (
              <TeachingKindsForm userId={p.id} initial={teachingKinds}
                canEdit={p.id !== me.profile.id && (memberships ?? []).some((m) => m.role === 'teacher' && m.active && can(me, 'staff.manage', m.center_id as string))} />
            ) : null}
            {p.id !== me.profile.id && can(me, 'roles.assign_global') ? (
              <Card title="الدور العام (رئاسة قسم وغيرها)">
                <GlobalRoles userId={p.id} roles={(globals ?? []).map((g) => g.role as string)} titles={RT} />
              </Card>
            ) : null}
            {canEditDetails ? (() => {
              // مراكز يجوز إضافته إليها معلماً أو موظفاً، عدا ما هو فيه أصلاً
              const inCenters = new Set((memberships ?? []).filter((m) => m.active && m.role !== 'center_supervisor').map((m) => m.center_id as string));
              const options = (activeCenters ?? []).filter((c) => !inCenters.has(c.id as string) && can(me, 'staff.manage', c.id as string)).map((c) => ({ id: c.id as string, name: c.name as string }));
              return options.length ? (
                <Card title="إضافة إلى مركز">
                  <AddToCenter userId={p.id} centers={options} />
                </Card>
              ) : null;
            })() : null}
            {canTransfer && transferFrom.length ? (
              <Card title="النقل بين المراكز">
                <TransferStaff userId={p.id} fromCenters={transferFrom} toCenters={activeCenters ?? []} />
              </Card>
            ) : null}
            {p.id !== me.profile.id && canEditDetails && transferFrom.length ? (
              <Card title="إزالة من مركز">
                <RemoveStaffFromCenter userId={p.id} centers={transferFrom} />
              </Card>
            ) : null}
            {p.id !== me.profile.id && (can(me, 'staff.reset_password') || can(me, 'users.disable') || canEditDetails || me.global_roles.includes('admin')) ? (
              <Card title="الحساب">
                <AccountActions userId={p.id} login={p.username ?? p.email ?? ''} active={p.active} canReset={can(me, 'staff.reset_password')} canToggle={can(me, 'users.disable')} canDelete={me.global_roles.includes('admin')} />
                {canEditDetails && p.username ? (
                  <div className="mt-4 border-t border-line-soft pt-4">
                    <ChangeUsername userId={p.id} username={p.username} />
                  </div>
                ) : null}
              </Card>
            ) : null}
          </aside>
        </div>
      ) : null}
    </div>
  );
}
