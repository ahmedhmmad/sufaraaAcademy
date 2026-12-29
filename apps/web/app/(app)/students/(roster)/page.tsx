import { circleLabel } from '@/lib/circle-label';
import { checkedAll } from '@/lib/server/query';
import { normalizeArabic } from '@/lib/arabic';
import { Suspense } from 'react';
import Link from 'next/link';
import { Badge, btnGhost, btnPrimary, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { can, centersWith, isAttendanceManager, studentsView } from '@/lib/me';
import { notFound } from 'next/navigation';
import { TeacherStudentCards, type TeacherStudentsOverview } from '../TeacherStudentCards';
import { requireSession } from '@/lib/server/session';
import { STUDENT_STATUS as STATUS_AR } from '@/lib/labels';
import { CenterFilter, CreateInCenter } from './RosterCenters';
import { getTemplate } from '@/lib/server/template';
import { Kpi } from '@/components/PageKit';
import { field, FilterBar, ListHeader, Pager, primaryLink } from '@/components/ListKit';
import { RosterTable } from './RosterTable';
import { PlanAlertBadge, TeacherCircleBar, type PlanAlert } from '../TeacherStudentsBar';
import { TransferRequests, type TransferRequestRow } from '../../circles/[id]/TransferRequest';

const ESTATE_AR: Record<string, string> = { regular: 'مسجّل', paused: 'متوقف', lapsed: 'منقطع' };

/** قسم «طلبات النقل» (D154): ما ينتظر قراري وطلباتي القائمة أولاً، والسجل تحتها مطوياً */
function TransfersSection({ rows }: { rows: TransferRequestRow[] }) {
  if (!rows.length) return null;
  const open = rows.filter((r) => r.status === 'pending' || r.status === 'pending_target');
  const closed = rows.filter((r) => !open.includes(r));
  return (
    <section id="transfers" className="space-y-3 rounded-2xl border border-line bg-white p-5 shadow-card">
      <h2 className="flex items-center gap-2 text-lg font-extrabold text-navy">
        طلبات النقل والضم {open.length ? <Badge tone="gold">{open.length}</Badge> : null}
      </h2>
      {open.length ? <TransferRequests rows={open} withStudent /> : <p className="text-sm text-ink-muted">لا طلب قائم.</p>}
      {closed.length ? (
        <details>
          <summary className="cursor-pointer text-sm font-bold text-gold-700">السجل ({closed.length})</summary>
          <div className="mt-2"><TransferRequests rows={closed} withStudent /></div>
        </details>
      ) : null}
    </section>
  );
}


export default async function StudentsPage({ searchParams }: { searchParams: Promise<{ center?: string; status?: string; q?: string; unassigned?: string; page?: string; circle?: string; plan?: string; pending?: string; estate?: string }> }) {
  const { center, status, q: search, unassigned, page: pageParam, circle: circleParam, plan, pending, estate } = await searchParams;
  // D243: تصفية بحالة التسجيل (للطالب تسجيل نشط واحد على الأقل بهذه الحالة)
  const estateSel = estate === 'regular' || estate === 'paused' || estate === 'lapsed' ? estate : null;
  const unassignedOnly = unassigned === '1';
  // D228: الطلاب المسجَّلون من تقرير المعلم بلا رقم هوية («بيانات ناقصة»)
  const pendingOnly = pending === '1';
  const { supabase, me } = await requireSession();
  const view = studentsView(me);
  if (view === 'none') notFound(); // D159
  const teacherOnly = (me.memberships.some((m) => m.role === 'teacher') && !isAttendanceManager(me)) || view === 'own';
  const templateReady = getTemplate();
  const monthStart = `${new Date().toISOString().slice(0, 7)}-01`;
  const progressQuery = () => supabase.from('student_progress').select('student_id, current_juz');
  const workQuery = () => supabase.from('student_work').select('student_id, quarters').eq('kind', 'new_memorization').gte('work_date', monthStart).is('voided_at', null);
  async function loadRoster() {
    const loadOwnIds = () => supabase.rpc('small_teacher_roster_ids').throwOnError();
    const [{ data: myCircleRows }, ownIds] = await Promise.all([
      teacherOnly
        ? supabase.from('circle_teachers').select('circle_id, circles!inner(name, group_note, active)').eq('user_id', me.profile.id).is('valid_to', null).eq('circles.active', true).throwOnError()
        : { data: [] },
      teacherOnly && !circleParam ? loadOwnIds() : null,
    ]);
    const myCircles = [...new Map((myCircleRows ?? []).map((r) => {
      // «الاسم - الفرعي» يميّز دورتين بالاسم نفسه (D223)
      const c = r.circles as unknown as { name: string; group_note: string | null };
      return [r.circle_id as string, circleLabel(c.name, c.group_note)] as const;
    })).entries()]
      .map(([id, name]) => ({ id, name }))
      .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
    const circleSel = myCircles.find((c) => c.id === circleParam)?.id ?? null;
    // Use primary-key lookups for ordinary groups. The joined query handles larger
    // rosters without putting an unbounded list of UUIDs in a PostgREST URL.
    const maxIds = 100;
    const members = circleSel
      ? (await supabase.from('enrollments').select('student_id').eq('circle_id', circleSel).eq('status', 'active').limit(maxIds + 1).throwOnError()).data
      : null;
    const ids: string[] | null = members && members.length <= maxIds
      ? members.map((member) => member.student_id)
      : teacherOnly && !circleSel
        ? (ownIds ?? await loadOwnIds()).data
        : null;
    if (ids?.length === 0) return { students: [], enrollments: [], circleSel, myCircles };
    const fields = 'id, status, home_center_id, pending_identity, centers(name), profiles!students_profile_id_fkey!inner(full_name, username, gender)';
    const table = supabase.from('students');
    let q = (ids
      ? table.select(fields).in('id', ids)
      : circleSel
        ? table.select(`${fields}, selected:enrollments!inner(circle_id)`).eq('selected.circle_id', circleSel).eq('selected.status', 'active')
        : table.select(fields))
      .order('created_at', { ascending: false }).limit(3000);
    // الممسوح بطلبه (spec/94) بديل بلا اسم لشهاداته أو مكافآته، لا يظهر في القوائم
    q = q.is('profiles.pseudonymized_at', null);
    if (center) q = q.eq('home_center_id', center);
    if (status && STATUS_AR[status]) q = q.eq('status', status);
    if (pendingOnly) q = q.eq('pending_identity', true);
    if (search?.trim()) q = q.ilike('profiles.name_norm', `%${normalizeArabic(search).replace(/[%_]/g, '')}%`);
    const memberships = supabase.from('enrollments').select('student_id, circle_id, attendance_state, circles(name, group_note)').eq('status', 'active');
    // A bounded, unfiltered teacher roster fits on one page. Fetch its row details
    // alongside names and memberships once the authorized IDs are available.
    const earlyIds = teacherOnly && ids && ids.length <= 100 && !center && !status && !search && !plan && !pendingOnly && !unassignedOnly && !circleParam && await templateReady === 'figma' ? ids : null;
    async function loadStudentRows() {
      if (!earlyIds) return q.throwOnError();
      const { data } = await supabase.rpc('bounded_roster_records').throwOnError();
      const rows = (data ?? []) as { id: string; status: string; home_center_id: string; pending_identity: boolean; full_name: string; username: string | null }[];
      if (!rows.length) return { data: [] };
      const centerIds = [...new Set(rows.map(row => row.home_center_id).filter((id): id is string => !!id))];
      const centers = centerIds.length ? await supabase.from('centers').select('id, name').in('id', centerIds).throwOnError() : { data: [] };
      const centerById = new Map(centers.data?.map(center => [center.id, center]));
      return { data: rows.map(row => ({ ...row, profiles: { full_name: row.full_name, username: row.username }, centers: centerById.get(row.home_center_id) ?? null })) };
    }
    const [{ data: students }, { data: enrollments }, details] = await checkedAll([
      loadStudentRows(),
      ids ? memberships.in('student_id', ids) : memberships,
      earlyIds ? checkedAll([progressQuery().in('student_id', earlyIds), workQuery().in('student_id', earlyIds).limit(20000)]) : null,
    ]);
    return { students, enrollments, circleSel, myCircles, details, earlyIds };
  }

  const [{ students, enrollments, circleSel, myCircles, details, earlyIds }, transfers, summary, alerts, template] = await Promise.all([
    loadRoster(),
    supabase.rpc('my_transfer_requests'),
    teacherOnly ? supabase.rpc('teacher_students_overview') : Promise.resolve({ data: null }),
    teacherOnly ? supabase.rpc('teacher_plan_alerts').throwOnError() : Promise.resolve({ data: [] }),
    templateReady,
  ]);
  const transferRows = (transfers.data ?? []) as TransferRequestRow[];
  const overview = summary.data as TeacherStudentsOverview | null;
  const alertRows = alerts.data;
  const circlesOf = new Map<string, string[]>();
  const stateOf = new Map<string, Set<string>>();
  for (const e of enrollments ?? []) {
    const c = e.circles as unknown as { name: string; group_note: string | null } | null;
    const name = c ? circleLabel(c.name, c.group_note) : null;
    const st = (e as { attendance_state?: string | null }).attendance_state ?? 'regular';
    if (name) circlesOf.set(e.student_id, [...(circlesOf.get(e.student_id) ?? []), st === 'regular' ? name : `${name} (${ESTATE_AR[st] ?? st})`]);
    stateOf.set(e.student_id, new Set([...(stateOf.get(e.student_id) ?? []), st]));
  }

  const creatable = centersWith(me, 'users.create_student');
  const alertOf = new Map(((alertRows ?? []) as { student_id: string; alert: PlanAlert | null }[]).filter((a) => a.alert).map((a) => [a.student_id, a.alert!]));

  // D297: من صفّى بحلقة أو دورة يضيف إليها مباشرة
  const addHref = circleSel ? `/students/new?circle=${circleSel}` : '/students/new';
  const planOnly = teacherOnly && plan === 'review';
  const myIds = new Set(myCircles.map((c) => c.id));
  const mine = new Set((enrollments ?? []).filter((e) => myIds.has(e.circle_id)).map((e) => e.student_id));
  const scoped = view === 'own' ? (students ?? []).filter((s) => mine.has(s.id)) : (students ?? []);
  const shown = scoped.filter((s) => (!planOnly || alertOf.has(s.id)) && (!estateSel || stateOf.get(s.id)?.has(estateSel)));
  const reviewCount = scoped.filter((s) => alertOf.has(s.id)).length;
  const teacherKeep = { ...(circleSel ? { circle: circleSel } : {}), ...(planOnly ? { plan: 'review' } : {}), ...(pendingOnly ? { pending: '1' } : {}) };
  const pendingCount = scoped.filter((s) => s.pending_identity).length;
  const pendingBadge = <Badge tone="gold">بيانات ناقصة</Badge>;
  const pendingFilter = pendingOnly || pendingCount ? (
    <div className="flex justify-end">
      <Link
        href={`/students?${new URLSearchParams({ ...(circleSel ? { circle: circleSel } : {}), ...(center ? { center } : {}), ...(pendingOnly ? {} : { pending: '1' }) }).toString()}#students-table`}
        aria-pressed={pendingOnly}
        className={`inline-flex h-10 items-center gap-2 rounded-xl border px-4 text-sm font-bold transition ${pendingOnly ? 'border-gold bg-gold-soft text-gold-700' : 'border-line bg-white text-navy hover:border-gold/60'}`}
      >
        بيانات ناقصة (بلا رقم هوية)
        <span className="inline-flex h-6 min-w-6 items-center justify-center rounded-full bg-navy px-1.5 text-xs tabular-nums text-white">{pendingCount}</span>
      </Link>
    </div>
  ) : null;
  const planFilter = teacherOnly ? (
    <div className="flex justify-end">
      <Link
        href={planOnly ? `/students?${new URLSearchParams(circleSel ? { circle: circleSel } : {}).toString()}#students-table` : `/students?${new URLSearchParams({ ...(circleSel ? { circle: circleSel } : {}), plan: 'review' }).toString()}#students-table`}
        aria-pressed={planOnly}
        className={`inline-flex h-10 items-center gap-2 rounded-xl border px-4 text-sm font-bold transition ${planOnly ? 'border-gold bg-gold-soft text-gold-700' : 'border-line bg-white text-navy hover:border-gold/60'}`}
      >
        تحتاج خطتهم إلى مراجعة
        <span className="inline-flex h-6 min-w-6 items-center justify-center rounded-full bg-navy px-1.5 text-xs tabular-nums text-white">{reviewCount}</span>
      </Link>
    </div>
  ) : null;

  // قائمة الطلاب (إعادة هيكلة بطلب المالك، spec/32): مؤشرات تقود إلى إجراء، وتصفية، وجدول بتقدّم كل طالب
  if (template === 'figma') {
    // الترتيب بالمركز ثم الاسم: الترقيم المسلسل يتبع ترتيباً مقروءاً
    const nm = (x: { profiles: unknown }) => (x.profiles as { full_name: string }).full_name;
    const cn = (x: { centers: unknown }) => (x.centers as { name: string } | null)?.name ?? '';
    const all = [...shown].sort((a, b) => cn(a).localeCompare(cn(b), 'ar') || nm(a).localeCompare(nm(b), 'ar'));
    const active = all.filter((s) => s.status === 'active');
    const unassigned = active.filter((s) => !circlesOf.get(s.id)?.length);

    const list = unassignedOnly ? unassigned : all;
    const keep = (extra: Record<string, string>) => `/students?${new URLSearchParams({ ...(center ? { center } : {}), ...teacherKeep, ...extra }).toString()}`;
    // صفحات من 100: جدول بألف صف يُتعب القراءة والمتصفح
    const PAGE = 100;
    const pages = Math.max(1, Math.ceil(list.length / PAGE));
    const page = Math.min(pages, Math.max(1, Number.parseInt(pageParam ?? '1', 10) || 1));
    const offset = (page - 1) * PAGE;
    const visible = list.slice(offset, offset + PAGE);
    const pageIds = visible.map((student) => student.id);
    const progress = progressQuery();
    const work = workQuery();
    const [{ data: prog }, { data: monthWork }] = details && overview && earlyIds?.length === pageIds.length ? details : all.length
      ? await checkedAll([
          pageIds.length ? progress.in('student_id', pageIds) : Promise.resolve({ data: [] }),
          overview
            ? (pageIds.length ? work.in('student_id', pageIds).limit(20000) : Promise.resolve({ data: [] }))
            : work.limit(20000),
        ])
      : [{ data: [] as { student_id: string; current_juz: number }[] }, { data: [] as { student_id: string; quarters: number }[] }];
    const juzOf = new Map((prog ?? []).map((p) => [p.student_id as string, p.current_juz as number]));
    const monthOf = new Map<string, number>();
    for (const w of monthWork ?? []) monthOf.set(w.student_id, (monthOf.get(w.student_id) ?? 0) + w.quarters);
    const workedThisMonth = active.filter((s) => monthOf.get(s.id));
    const pageHref = (n: number) =>
      `/students?${new URLSearchParams({ ...(search?.trim() ? { q: search.trim() } : {}), ...(center ? { center } : {}), ...(status ? { status } : {}), ...(estateSel ? { estate: estateSel } : {}), ...(unassignedOnly ? { unassigned: '1' } : {}), ...teacherKeep, ...(n > 1 ? { page: String(n) } : {}) }).toString()}`;

    return (
      <div className="space-y-6">
        <ListHeader
          title={teacherOnly ? 'طلابي' : 'الطلاب'}
          subtitle={teacherOnly ? undefined : 'طلاب مراكزك: أين يدرس كل طالب، وجزؤه الحالي، وحفظه هذا الشهر'}
          action={teacherOnly ? (
            <div className="flex flex-wrap gap-2">
              <Link href={addHref} className={primaryLink}>إضافة طالب</Link>
            </div>
          ) : can(me, 'users.create_student') ? (
            <Suspense><CreateInCenter allowed={creatable}><Link href="/students/new" className={primaryLink}>إضافة طالب</Link></CreateInCenter></Suspense>
          ) : null}
        />
        <TransfersSection rows={transferRows} />
        {teacherOnly && myCircles.length > 1 ? <TeacherCircleBar circles={myCircles} current={circleSel} keep={planOnly ? { plan: 'review' } : {}} /> : null}
        {overview ? <TeacherStudentCards o={overview} /> : (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
          <Kpi label="الطلاب النشطون" value={active.length} unit="طالب" hint={`من ${all.length} في السجل`} icon="students" accent="navy" />
          <Link href={keep({ unassigned: '1' })} className="block h-full">
            <Kpi label="غير مسجَّلين في حلقة" value={unassigned.length} hint={unassigned.length ? 'اضغط لعرضهم وتسجيلهم' : 'كل الطلاب النشطين في حلقات'} icon="alert" accent="gold" />
          </Link>
          <Kpi label="حفظوا هذا الشهر" value={workedThisMonth.length} unit={`من ${active.length}`} hint="طلاب سُجّل لهم حفظ جديد هذا الشهر" icon="book" accent="green" />
          <Kpi label="موقوفون أو غادروا" value={all.filter((s) => s.status === 'suspended' || s.status === 'left' || s.status === 'expelled').length} hint="قابلون لإعادة التفعيل من صفحاتهم" icon="clock" accent="info" />
        </div>
        )}
        <FilterBar action="/students" clearHref="/students">
          {Object.entries(teacherKeep).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}
          <input name="q" defaultValue={search ?? ''} placeholder="بحث بالاسم" className={`${field} min-w-52`} />
          <CenterFilter selected={center} className={`${field} min-w-40`}/>
          <select name="status" defaultValue={status ?? ''} className={`${field} min-w-32`}>
            <option value="">كل الحالات</option>
            {Object.entries(STATUS_AR).map(([k, v]) => <option key={k} value={k}>{v.label}</option>)}
          </select>
          <select name="estate" defaultValue={estateSel ?? ''} className={`${field} min-w-36`} aria-label="حالة التسجيل">
            <option value="">كل حالات التسجيل</option>
            {Object.entries(ESTATE_AR).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
        </FilterBar>
        {unassignedOnly ? (
          <p className="text-sm font-bold text-gold-700">
            تعرض الطلاب النشطين غير المسجَّلين في حلقة · <Link href={keep({})} className="underline">عرض الكل</Link>
          </p>
        ) : null}
        <div id="students-table" className="scroll-mt-24" />
        {planFilter}
        {pendingFilter}
        {teacherOnly ? null : (
          <div className="flex justify-end">
            <Link href="/students/state-changes" className="text-sm font-bold text-navy hover:underline">تغيّرات حالة التسجيل</Link>
          </div>
        )}
        {list.length ? (
          <RosterTable teacherOnly={teacherOnly} offset={offset} rows={visible.map((s) => {
            const profile = s.profiles as unknown as { full_name: string; username: string | null };
            return {
              id: s.id, status: s.status, name: profile.full_name, username: profile.username,
              center: (s.centers as unknown as { name: string } | null)?.name ?? null,
              circles: circlesOf.get(s.id) ?? [], juz: juzOf.get(s.id) ?? null,
              quarters: monthOf.get(s.id) ?? 0, alert: alertOf.get(s.id) ?? null, pending: s.pending_identity === true,
            };
          })} />
        ) : (
          <Empty>لا طلاب مطابقون.</Empty>
        )}
        <Pager page={page} pages={pages} total={list.length} from={offset + 1} to={Math.min(list.length, offset + PAGE)} href={pageHref} />
      </div>
    );
  }

  return (
    <>
      <PageHeader
        title={teacherOnly ? 'طلابي' : 'الطلاب'}
        subtitle={teacherOnly ? 'طلاب حلقاتك: اضغط اسم الطالب لعرض إنجازه وبياناته واختباراته وحضوره' : 'الطلاب في مراكزك. يدخل الطالب باسم المستخدم، وكلمته المؤقتة تُسلَّم يدوياً'}
        actions={teacherOnly ? (
          <div className="flex flex-wrap gap-2">
            <Link href={addHref} className={btnPrimary}>إضافة طالب</Link>
          </div>
        ) : undefined}
      />
      {transferRows.length ? <div className="mb-5"><TransfersSection rows={transferRows} /></div> : null}
      {can(me, 'users.create_student') ? <Suspense><CreateInCenter allowed={creatable} defaultCenterId={center} /></Suspense> : null}
      {teacherOnly && myCircles.length > 1 ? <div className="mb-5"><TeacherCircleBar circles={myCircles} current={circleSel} keep={planOnly ? { plan: 'review' } : {}} /></div> : null}
      {overview ? <div className="mb-5"><TeacherStudentCards o={overview} /></div> : null}
      <Card>
        {planFilter ? <div className="mb-4">{planFilter}</div> : null}
        {pendingFilter ? <div className="mb-4">{pendingFilter}</div> : null}
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          {Object.entries(teacherKeep).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">بحث بالاسم</span>
            <input name="q" defaultValue={search ?? ''} className={`${inputCls} min-w-44`} placeholder="جزء من الاسم" />
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">المركز</span>
            <CenterFilter selected={center} className={`${inputCls} min-w-40`}/>
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">الحالة</span>
            <select name="status" defaultValue={status ?? ''} className={`${inputCls} min-w-32`}>
              <option value="">الكل</option>
              {Object.entries(STATUS_AR).map(([k, v]) => (
                <option key={k} value={k}>
                  {v.label}
                </option>
              ))}
            </select>
          </label>
          <button type="submit" className={btnGhost}>
            تصفية
          </button>
        </form>

        {shown.length ? (
          <Table head={['الطالب', 'اسم الدخول', 'المركز', 'الحلقات', 'الحالة']}>
            {shown.map((s) => {
              const p = s.profiles as unknown as { full_name: string; username: string | null };
              const st = STATUS_AR[s.status]!;
              return (
                <tr key={s.id}>
                  <td className={td}>
                    <Link href={`/students/${s.id}`} className="font-medium text-navy underline-offset-2 hover:underline">
                      {p.full_name}
                    </Link>
                    {alertOf.get(s.id) ? <PlanAlertBadge alert={alertOf.get(s.id)!} /> : null}
                    {s.pending_identity ? pendingBadge : null}
                  </td>
                  <td className={td} dir="ltr"><span className="font-mono text-xs">{p.username}</span></td>
                  <td className={td}>{(s.centers as unknown as { name: string } | null)?.name}</td>
                  <td className={td}>
                    {circlesOf.get(s.id)?.map((n) => (
                      <Badge key={n} tone="gray">
                        {n}
                      </Badge>
                    )) ?? <span className="text-ink-muted">غير مسجَّل</span>}
                  </td>
                  <td className={td}><Badge tone={st.tone}>{st.label}</Badge></td>
                </tr>
              );
            })}
          </Table>
        ) : (
          <Empty>لا طلاب مطابقون.</Empty>
        )}
      </Card>
    </>
  );
}
