import { getTeachingKinds } from '@/lib/server/teaching-kinds';
import { sessionDay } from '@/lib/server/session-day';
import { Suspense } from 'react';
import { KindTag, kindStripe } from '@/components/CircleKind';
import Link from 'next/link';
import { Icon } from '@/components/icons';
import { Badge, btnGold, Card, Empty, Meter } from '@/components/ui';
import { EXAM_KIND_AR, EXAM_STATUS } from '@/lib/labels';
import { can, isAttendanceManager, screenHidden } from '@/lib/me';
import { dailySummaryText } from '@/lib/daily-summary';
import { nextSession, sessionLabel, type SessionSlot } from '@/lib/next-session';
import { formatQuarters } from '@/lib/quarters';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { getRoleTitles } from '@/lib/server/role-titles';
import { loadMonthReports, MonthReportsCard } from './MonthReportsCard';
import { getPendingTasks } from '@/lib/server/pending-actions';
import { AttendanceCard } from './AttendanceCard';
import { CenterOverview, loadCenterOverview } from './CenterOverview';
import { FigmaHome } from './FigmaHome';
import { TeacherHome, type TeacherHomeData } from './TeacherHome';
import { circleLabel } from '@/lib/circle-label';
import { CourseStateCard, CourseStateTiles } from '@/components/CourseStateTiles';
import { splitCourses } from '@/lib/course-states';
import { loadCourseStates } from '@/lib/server/course-states';

type Session = Awaited<ReturnType<typeof requireSession>>;
type Supabase = Session['supabase'];

/** عدّ سريع: الأرقام تأتي من RLS، فكل مستخدم يرى أرقام ما يحق له فقط */
async function count(supabase: Supabase, table: string, filter?: (q: any) => any) {
  let q = supabase.from(table).select('*', { count: 'exact', head: true });
  if (filter) q = filter(q);
  const { count: n, error } = await q;
  if (error) throw new Error(`${table}: ${error.message}`);
  return n ?? 0;
}

const isoDow = (d: Date) => ((d.getUTCDay() + 6) % 7) + 1;
const isoDate = (d: Date) => d.toISOString().slice(0, 10);
const pctOf = (a: number, b: number) => (b > 0 ? Math.round((a / b) * 100) : 0);

function Kpi({ label, value, unit, hint, icon, tone = 'navy', pct, href }: { label: string; value: number | string; unit?: string; hint?: string; icon: keyof typeof Icon; tone?: 'navy' | 'gold' | 'green'; pct?: number; href: string }) {
  const bar = { navy: 'bg-primary-container', gold: 'bg-gold-gradient', green: 'bg-navy-400' }[tone];
  return (
    <Link href={href} className="group relative flex flex-col justify-between overflow-hidden rounded-2xl border border-line bg-white p-5 shadow-card transition hover:border-gold hover:shadow-hover">
      <div className="flex items-start justify-between gap-3">
        <span className="text-sm font-bold text-ink-muted">{label}</span>
        <span className="flex h-10 w-10 items-center justify-center rounded-xl bg-navy-50 text-primary-container transition group-hover:bg-gold-100 group-hover:text-gold-700">{Icon[icon]('h-5 w-5')}</span>
      </div>
      <div className="mt-3 flex items-baseline gap-2">
        <span className="text-4xl font-extrabold tabular-nums leading-none text-primary-container">{value}</span>
        {unit ? <span className="text-sm text-ink-muted">{unit}</span> : null}
      </div>
      {hint ? <div className="mt-1.5 text-xs text-ink-muted">{hint}</div> : null}
      <div className="mt-4 h-1.5 overflow-hidden rounded-full bg-navy-50">
        <div className={`h-full rounded-full ${bar}`} style={{ width: `${Math.max(6, Math.min(100, pct ?? 100))}%` }} />
      </div>
    </Link>
  );
}

export default async function Home() {
  const session = await requireSession();
  const { me } = session;
  const isStaff = me.global_roles.length > 0 || me.memberships.length > 0;
  return isStaff ? <StaffDashboard session={session} /> : <FamilyDashboard session={session} />;
}

type DashboardIndicators = Record<'students' | 'teachers' | 'work' | 'att_present' | 'att_total' | 'scoring' | 'scored' | 'scheduled', number>;
interface CircleToday {
  id: string;
  name: string;
  type: string;
  sub_code: string | null;
  group_note: string | null;
  centers: { name: string } | null;
  circle_teachers: { kind: string; valid_to: string | null; profiles: { full_name: string } | null }[];
}
interface TeacherDay {
  date: string;
  work_enabled: boolean;
  attendance: { status: string; entered_at: string; center_id: string } | null;
  circles: { id: string }[];
}
interface WeekRow {
  date: string;
  status: string;
}

const WEEK_STATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'red' | 'info' | 'gray' }> = {
  present: { label: 'حاضر', tone: 'green' },
  excused: { label: 'إجازة', tone: 'info' },
  absent: { label: 'غائب', tone: 'red' },
  pending: { label: 'اليوم', tone: 'gold' },
  unrecorded: { label: 'لم يُسجَّل', tone: 'gold' },
  not_due: { label: 'راحة', tone: 'gray' },
};

async function StaffDashboard({ session }: { session: Session }) {
  const { supabase, me } = session;
  const now = new Date();
  const dow = isoDow(now);
  const dateIso = isoDate(now);
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  // جلسة رصد عبرت منتصف الليل: الرئيسية على يومها، فلا يُسجَّل حضور اليوم الجديد بدل إكمالها
  const openDay = isTeacher ? await sessionDay(supabase, now) : null;

  // المعلم وحده (لا مشرف ولا إدارة): شاشته الرئيسية (D149، spec/62)
  if (isTeacher && !isAttendanceManager(me)) {
    const [home, td, pend, alerts, progress, overview] = await Promise.all([
      supabase.rpc('teacher_home'),
      supabase.rpc('list_teacher_day', { p_date: openDay }),
      getPendingTasks(supabase),
      supabase.rpc('teacher_plan_alerts'),
      supabase.rpc('teacher_plan_progress'),
      // «النشطون هذا الشهر» من دالة «طلابي» نفسها (D150): رقم واحد في الشاشتين
      supabase.rpc('teacher_students_overview'),
    ]);
    for (const r of [home, progress, overview]) if (r.error) throw new Error(r.error.message);
    const homeData = home.data as TeacherHomeData;
    const planned = ((progress.data as { students: { plan_quarters: number | null; done_quarters: number }[] }).students ?? []).filter((r) => Number(r.plan_quarters) > 0);
    const tday = (td.data ?? null) as TeacherDay | null;
    const workDate = tday?.date ?? homeData.date;
    const [next, timeZone, summaries] = await Promise.all([
      loadTeacherNextSession(supabase, homeData, now),
      loadTeacherAttendanceTimezone(supabase, tday?.attendance),
      loadTeacherSummaries(supabase, homeData, workDate, me.profile),
    ]);
    // طلاب تحتاج خطتهم إلى مراجعة (D147): بند يفتح «طلابي» مفلترة
    const review = ((alerts.data ?? []) as { alert: string | null; student_id: string; name: string }[]).filter((a) => a.alert).map((a) => ({ id: a.student_id, name: a.name }));
    const pending = pend.tasks.map((p) => ({ title: p.title, link: p.link }));
    const teachingKinds = await getTeachingKinds(supabase);
    return (
      <TeacherHome
        name={me.profile.full_name}
        gender={me.profile.gender}
        today={workDate}
        resume={!!openDay}
        data={homeData}
        nextSession={next}
        activeMonth={Number((overview.data as { active_month: number }).active_month)}
        plan={{ done: planned.reduce((n, r) => n + Number(r.done_quarters), 0), target: planned.reduce((n, r) => n + Number(r.plan_quarters), 0) }}
        attendance={{ recordedAt: tday?.attendance?.entered_at ?? null, timeZone, excused: tday?.attendance?.status === 'excused', hasCircles: (tday?.circles.length ?? 0) > 0 }}
        canStart={!!tday?.work_enabled && tday.circles.length > 0}
        review={review}
        pending={pending}
        summaries={summaries}
        openCircle={can(me, 'circles.teacher_open') && teachingKinds.includes('hifz')}
        requestCourse={can(me, 'courses.request') && teachingKinds.includes('course')}
      />
    );
  }

  // 10-1 (D97): لوحة المراكز للإدارة ومشرف المركز (النطاق من القاعدة)
  const manager = me.global_roles.length > 0 || me.memberships.some((m) => m.role === 'center_supervisor');
  const showCircles = isTeacher || me.memberships.some((m) => m.role === 'center_supervisor');
  const centerIds = me.active_role === 'center_supervisor' ? me.memberships.filter(m => m.role === 'center_supervisor').map(m => m.center_id) : null;
  // spec/116: الدورات القائمة والمنتهية للإدارة ومشرف الدورات ومشرف المركز، لا لمشرف التحفيظ ولا المحاسب
  const seesCourses = centerIds !== null || me.global_roles.some((r) => ['admin', 'academy_director', 'general_supervisor', 'secretary', 'courses_supervisor'].includes(r)) || me.memberships.some((m) => m.role === 'center_supervisor');
  const examList = supabase.from('exams').select('id, title, kind, status').in('status', ['scoring', 'scored', 'pending_department', 'scheduled']);
  const templatePromise = getTemplate();
  const from = isoDate(new Date(now.getTime() - 6 * 86_400_000));
  const [
    indicators, [{ data: pendingJuz, count: totalPendingJuz }, { data: liveExams }],
    { scheduled, circles, enrolled, worked },
    { data: dayData }, { data: weekData }, { tasks: pending }, centers, template, RT, courseRows, monthReports,
  ] = await Promise.all([
    centerIds !== null
      ? supabase.rpc('center_dashboard_indicators', { p_centers: centerIds, p_day: dateIso }).single().throwOnError().then(({ data }) => data as DashboardIndicators)
      : checkedAll([
      count(supabase, 'students', (q) => q.eq('status', 'active')),
      count(supabase, 'teacher_attendance', (q) => q.eq('work_date', dateIso).in('status', ['present', 'excused'])),
      count(supabase, 'student_work', (q) => q.eq('work_date', dateIso).is('voided_at', null)),
      supabase.from('student_attendance').select('status').eq('work_date', dateIso).limit(10000),
      supabase.rpc('dashboard_exam_counts').single(),
    ]).then(([students, teachers, work, attendance, exams]): DashboardIndicators => ({
      students, teachers, work, att_total: attendance.data?.length ?? 0,
      att_present: attendance.data?.filter(row => ['present', 'late'].includes(row.status)).length ?? 0,
      ...(exams.data as Pick<DashboardIndicators, 'scoring' | 'scored' | 'scheduled'>),
    })),
    checkedAll([
      supabase.from('student_progress').select('student_id, current_juz, quarters_in_current_juz, juz_limit_quarters, students(id, profiles!students_profile_id_fkey(full_name))', { count: 'exact' }).eq('juz_completion_pending', true).limit(4),
      (centerIds === null ? examList : examList.in('center_id', centerIds)).order('created_at', { ascending: false }).limit(3),
    ]),
    showCircles ? loadCirclesToday(supabase, dow, dateIso, true, centerIds)
      : templatePromise.then(template => loadCirclesToday(supabase, dow, dateIso, template !== 'figma', centerIds)),
    isTeacher ? supabase.rpc('list_teacher_day', { p_date: openDay }) : { data: null },
    isTeacher ? supabase.rpc('list_teacher_attendance', { p_user: me.profile.id, p_from: from, p_to: dateIso }) : { data: null },
    getPendingTasks(supabase),
    manager ? loadCenterOverview(supabase) : [],
    templatePromise,
    getRoleTitles(supabase),
    seesCourses ? loadCourseStates(supabase, me) : null,
    manager ? loadMonthReports(supabase, now) : null,
  ]);
  const { students, teachers: attendedToday, work: workToday, scoring: scoringCount, scored: scoredCount, scheduled: scheduledExams } = indicators;
  const pendingJuzCount = totalPendingJuz ?? 0;
  const day = dayData as TeacherDay | null;
  const week = (weekData ?? []) as WeekRow[];
  const roles = [...new Set([...me.global_roles, ...me.memberships.map((m) => m.role)])].map((r) => RT[r] ?? r);
  const attPct = pctOf(indicators.att_present, indicators.att_total);
  const tasks = pendingJuz?.length || liveExams?.length;
  // spec/32 ب-5: للإدارة ومشرف المركز: ما ينتظر قرارهم ثم ملخص المراكز أولاً
  const byState = courseRows ? splitCourses(courseRows) : null;
  const courseCounts = byState ? { running: byState.running.length, finished: byState.finished.length, stopped: byState.stopped.length } : null;
  const courseHref = (v: string) => `/sections/courses?state=${v}`;
  // الإدارة: بطاقة خامسة بين المؤشرات (طلب المالك 2026-12-22)؛ ومشرف الدورات ومشرف المركز: البطاقتان البارزتان
  const compactCourses = !['courses_supervisor', 'center_supervisor'].includes(me.active_role ?? '')
    && me.global_roles.some((r) => ['admin', 'academy_director', 'general_supervisor', 'secretary'].includes(r));
  const courseTiles = courseCounts && !compactCourses ? <CourseStateTiles counts={courseCounts} hrefOf={courseHref} /> : null;
  const courseCard = courseCounts && compactCourses ? <CourseStateCard counts={courseCounts} hrefOf={courseHref} /> : null;
  const monthCard = monthReports ? <MonthReportsCard {...monthReports} /> : null;
  const overview = manager ? (
    <>
      {pending.length ? (
        <Link href="/pending" className="flex items-center justify-between gap-3 rounded-2xl border border-gold bg-gold-soft px-5 py-4 shadow-card transition hover:shadow-hover">
          <span className="flex items-center gap-3 font-bold text-navy">
            {Icon.alert('h-5 w-5')} بانتظار إجرائك: {pending.length} {pending.length > 10 ? 'بنداً' : 'بنود'}
          </span>
          <span className="inline-flex items-center gap-1 text-sm font-bold text-gold-700">
            افتح {Icon.arrow('h-4 w-4')}
          </span>
        </Link>
      ) : null}
      {monthCard}
      <CenterOverview rows={centers} />
    </>
  ) : null;

  // قالب Figma: نفس البيانات بشكل آخر (D60)
  if (template === 'figma') {
    const weekCard = isTeacher ? (
      <Card title="سجل الحضور الأسبوعي">
        <div className="grid grid-cols-7 gap-1.5">
          {week.map((w) => {
            const st = WEEK_STATUS[w.status] ?? { label: w.status, tone: 'gray' as const };
            const weekday = new Date(`${w.date}T12:00:00Z`).toLocaleDateString('ar-EG', { weekday: 'short', timeZone: 'UTC' });
            const color = { green: 'bg-ok-bg text-ok-fg', gold: 'bg-warn-bg text-warn-fg', red: 'bg-bad-bg text-bad-fg', info: 'bg-info-bg text-info-fg', gray: 'bg-navy-50 text-ink-muted' }[st.tone];
            return (
              <div key={w.date} className={`flex flex-col items-center gap-1 rounded-xl px-1 py-2 text-center ${color}`}>
                <span className="text-[11px] font-bold">{weekday}</span>
                <span className="text-[10px] leading-tight">{st.label}</span>
              </div>
            );
          })}
        </div>
        <p className="mt-3 text-xs text-ink-muted">الغياب مشتق: يوم مجدول بلا إقرار يعقبه إقرار في يوم لاحق.</p>
      </Card>
    ) : null;
    // spec/32: المراكز بطاقةً بنمط القالب لا جدولاً ملحقاً
    const centersCard = manager ? centers.map((r) => ({
      id: r.id, name: r.name, students: r.students, newQuarters: r.new_quarters,
      attPct: r.att_total ? Math.round((r.att_present / r.att_total) * 100) : null,
    })) : null;
    return (
      <FigmaHome
        name={me.profile.full_name}
        isTeacher={isTeacher}
        canStudents={can(me, 'students.read') && !screenHidden(me, 'students')}
        dateLine={`${now.toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })} · ${now.toLocaleDateString('ar-SA-u-ca-islamic-umalqura', { day: 'numeric', month: 'long', year: 'numeric' })}`}
        stats={{ circlesToday: scheduled, teachersAttended: attendedToday, students, attPct, hasAtt: indicators.att_total > 0, workToday, examsLive: scoringCount + scoredCount + scheduledExams, scoring: scoringCount, scored: scoredCount }}
        circles={circles.map((c) => ({
          id: c.id,
          name: c.name,
          type: c.type,
          sub_code: c.sub_code,
          group_note: c.group_note,
          center: c.centers?.name ?? null,
          teacher: c.circle_teachers.find((t) => t.kind === 'main' && !t.valid_to)?.profiles?.full_name ?? null,
          enrolled: enrolled.get(c.id) ?? 0,
          done: worked.get(c.id) ?? 0,
        }))}
        pendingJuz={(pendingJuz ?? []).map((j) => ({
          student_id: j.student_id,
          current_juz: j.current_juz,
          quarters_in_current_juz: j.quarters_in_current_juz,
          juz_limit_quarters: j.juz_limit_quarters,
          studentId: (j.students as unknown as { id: string } | null)?.id ?? null,
          studentName: (j.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name ?? null,
        }))}
        pendingJuzCount={pendingJuzCount}
        liveExams={(liveExams ?? []) as { id: string; title: string; kind: string; status: string }[]}
        attendanceCard={isTeacher && day ? <AttendanceCard recordedAt={day.attendance?.entered_at ?? null} hasCircles={day.circles.length > 0} excused={day.attendance?.status === 'excused'} /> : null}
        weekCard={weekCard}
        courseTiles={courseTiles}
        courseCard={courseCard}
        monthCard={monthCard}
        pending={pending.slice(0, 5)}
        pendingCount={pending.length}
        centers={centersCard}
        showCircles={showCircles}
      />
    );
  }

  return (
    <div className="space-y-6">
      {/* بطاقة الهوية */}
      <section className="relative overflow-hidden rounded-2xl border border-line bg-white p-6 shadow-card sm:p-8">
        <div className="pointer-events-none absolute -left-16 -top-16 h-64 w-64 rounded-full bg-gold/10 blur-3xl" aria-hidden="true" />
        <div className="pointer-events-none absolute -right-20 top-1/2 h-80 w-80 rounded-full bg-navy-200/30 blur-3xl" aria-hidden="true" />
        <div className="relative flex flex-col gap-5 lg:flex-row lg:items-center lg:justify-between">
          <div className="flex items-start gap-4">
            <span className="flex h-20 w-20 shrink-0 items-center justify-center rounded-2xl ui-avatar bg-navy-gradient font-display text-4xl font-bold text-gold-300 shadow-md">{me.profile.full_name.trim().charAt(0)}</span>
            <div className="min-w-0">
              <h1 className="text-2xl font-extrabold text-primary-container sm:text-3xl">{me.profile.full_name}</h1>
              <div className="mt-2 flex flex-wrap items-center gap-2">
                {roles.map((r) => (
                  <Badge key={r} tone="amber">
                    {r}
                  </Badge>
                ))}
              </div>
              <p className="mt-3 font-display text-xl text-primary-container/80">«خَيْرُكُمْ مَنْ تَعَلَّمَ الْقُرْآنَ وَعَلَّمَهُ»</p>
            </div>
          </div>
          <div className="flex flex-wrap gap-2">
            {isTeacher ? (
              <Link href="/today" className={btnGold}>
                {Icon.today('h-5 w-5')} ابدأ يومي
              </Link>
            ) : null}
            {can(me, 'exams.create') ? (
              <Link href="/exams" className="inline-flex h-11 items-center gap-2 rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container transition hover:bg-navy-50">
                {Icon.exams('h-5 w-5')} الاختبارات
              </Link>
            ) : null}
          </div>
        </div>
      </section>

      {isTeacher && day ? <AttendanceCard recordedAt={day.attendance?.entered_at ?? null} hasCircles={day.circles.length > 0} excused={day.attendance?.status === 'excused'} /> : null}

      {courseTiles}

      {overview}

      {/* مؤشرات اليوم */}
      <div className={`grid grid-cols-2 gap-4 ${courseCard ? 'xl:grid-cols-5' : 'xl:grid-cols-4'}`}>
        <Kpi label="حلقات اليوم" value={scheduled} unit="حلقة" hint={`${attendedToday} معلم أقرّ حضوره`} icon="book" tone="navy" href="/circles" />
        <Kpi label="الطلاب النشطون" value={students} unit="طالب" hint={indicators.att_total ? `نسبة الحضور اليوم ${attPct}%` : 'لم يُسجَّل حضور بعد'} icon="students" tone="gold" pct={indicators.att_total ? attPct : 100} href={screenHidden(me, 'students') ? '/centers' : '/students'} />
        <Kpi label="أعمال سُجّلت اليوم" value={workToday} unit="سجل" hint="حفظ ومراجعة وواجبات" icon="chart" tone="green" href="/circles" />
        <Kpi label="اختبارات جارية" value={scoringCount + scoredCount + scheduledExams} unit="اختبار" hint={`${scoringCount} قيد الرصد · ${scoredCount} بانتظار الاعتماد`} icon="exams" tone="navy" href="/exams" />
        {courseCard}
      </div>

      <div className="grid gap-6 xl:grid-cols-[1fr_22rem]">
        {/* جدول حلقات اليوم */}
        <section>
          <div className="mb-4 flex items-center justify-between gap-3">
            <div>
              <h2 className="text-xl font-extrabold text-primary-container">جدول حلقات اليوم</h2>
              <p className="text-sm text-ink-muted">متابعة الحضور والتسميع ثم الدخول إلى شاشة الحلقة اليومية.</p>
            </div>
            <Badge tone="gray">{circles.length} حلقة</Badge>
          </div>
          {circles.length ? (
            <ul className="space-y-4">
              {circles.map((c) => {
                const main = c.circle_teachers.find((t) => t.kind === 'main' && !t.valid_to)?.profiles?.full_name;
                const n = enrolled.get(c.id) ?? 0;
                const done = worked.get(c.id) ?? 0;
                return (
                  <li key={c.id} className={`relative overflow-hidden rounded-2xl border border-line bg-white p-5 shadow-card transition hover:shadow-hover ${kindStripe(c.type)}`}>
                    <div className="flex flex-wrap items-start justify-between gap-4">
                      <div className="min-w-0">
                        <div className="mb-1.5 flex flex-wrap items-center gap-2">
                          <KindTag type={c.type} />
                          {c.centers?.name ? (
                            <span className="inline-flex items-center gap-1 text-xs text-ink-muted">
                              {Icon.pin('h-3.5 w-3.5')} {c.centers.name}
                            </span>
                          ) : null}
                        </div>
                        <h3 className="text-xl font-extrabold text-primary-container">{c.name}{c.sub_code ? <span className="ms-1.5 rounded bg-gold-soft px-1.5 text-[11px] font-bold text-gold-700">{c.sub_code}</span> : null}{c.group_note ? <span className="ms-1.5 text-[11px] font-normal text-ink-muted">- {c.group_note}</span> : null}</h3>
                        <p className="mt-1 text-sm text-ink-muted">{main ? `المعلم: ${main}` : 'لم يُعيَّن معلم رئيسي'}</p>
                      </div>
                      <div className="rounded-xl bg-navy-50 px-4 py-3 text-center">
                        <div className="text-2xl font-extrabold tabular-nums text-primary-container">
                          {done}
                          <span className="text-base font-bold text-ink-muted"> / {n}</span>
                        </div>
                        <div className="text-xs text-ink-muted">طلاب سُجّلت أعمالهم</div>
                      </div>
                    </div>
                    <div className="mt-4">
                      <Meter value={done} max={n || 1} label="تقدم تسجيل الأعمال اليوم" />
                    </div>
                    <div className="mt-4 flex justify-end">
                      <Link href={`/circles/${c.id}/day`} className="inline-flex h-10 items-center gap-2 rounded-xl bg-primary px-4 text-sm font-bold text-white transition hover:bg-navy-900">
                        {Icon.book('h-4 w-4')} دخول شاشة الحلقة
                      </Link>
                    </div>
                  </li>
                );
              })}
            </ul>
          ) : (
            <Empty>لا حلقات منعقدة اليوم حسب الجداول.</Empty>
          )}
        </section>

        {/* مهام وتنبيهات + حضور الأسبوع */}
        <aside className="space-y-6">
          <Card title="مهام وتنبيهات" action={tasks ? <Badge tone="gold">{(pendingJuzCount || 0) + (liveExams?.length ?? 0)}</Badge> : undefined}>
            {tasks ? (
              <ul className="space-y-3">
                {pendingJuz?.map((p) => (
                  <li key={p.student_id} className="rounded-xl border border-warn-bd bg-warn-bg p-3 text-sm">
                    <div className="font-bold text-warn-fg">بانتظار تأكيد ختم القرآن</div>
                    <p className="mt-1 text-ink-muted">
                      بلغ <Link href={`/students/${(p.students as unknown as { id: string } | null)?.id}`} className="font-bold text-primary-container hover:underline">{(p.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name}</Link> نهاية آخر جزء في حفظه، ويحتاج تأكيد ختم القرآن.
                    </p>
                  </li>
                ))}
                {liveExams?.map((e) => {
                  const st = EXAM_STATUS[e.status]!;
                  return (
                    <li key={e.id} className="rounded-xl border border-line bg-navy-50/60 p-3 text-sm">
                      <div className="flex items-center justify-between gap-2">
                        <Link href={`/exams/${e.id}`} className="min-w-0 truncate font-bold text-primary-container hover:underline">
                          {e.title}
                        </Link>
                        <Badge tone={st.tone}>{st.label}</Badge>
                      </div>
                      <p className="mt-1 text-xs text-ink-muted">{EXAM_KIND_AR[e.kind] ?? e.kind}</p>
                    </li>
                  );
                })}
              </ul>
            ) : (
              <p className="rounded-xl bg-ok-bg px-3 py-4 text-sm text-ok-fg">لا شيء معلَّق الآن. بارك الله في جهودكم.</p>
            )}
          </Card>

          {isTeacher ? (
            <Card title="سجل الحضور الأسبوعي">
              <div className="grid grid-cols-7 gap-1.5">
                {week.map((w) => {
                  const st = WEEK_STATUS[w.status] ?? { label: w.status, tone: 'gray' as const };
                  const weekday = new Date(`${w.date}T12:00:00Z`).toLocaleDateString('ar-EG', { weekday: 'short', timeZone: 'UTC' });
                  const color = { green: 'bg-ok-bg text-ok-fg', gold: 'bg-warn-bg text-warn-fg', red: 'bg-bad-bg text-bad-fg', info: 'bg-info-bg text-info-fg', gray: 'bg-navy-50 text-ink-muted' }[st.tone];
                  return (
                    <div key={w.date} className={`flex flex-col items-center gap-1 rounded-xl px-1 py-2 text-center ${color}`}>
                      <span className="text-[11px] font-bold">{weekday}</span>
                      <span className="text-[10px] leading-tight">{st.label}</span>
                    </div>
                  );
                })}
              </div>
              <p className="mt-3 text-xs text-ink-muted">الغياب مشتق: يوم مجدول بلا إقرار يعقبه إقرار في يوم لاحق.</p>
            </Card>
          ) : null}

          <section className="relative overflow-hidden rounded-2xl bg-primary p-5 text-white shadow-lift">
            <div className="pointer-events-none absolute -bottom-10 -start-10 h-40 w-40 rounded-full bg-gold/15 blur-3xl" aria-hidden="true" />
            <h3 className="text-lg font-extrabold">روابط سريعة</h3>
            <ul className="mt-3 space-y-2 text-sm font-bold">
              {can(me, 'users.create_student') && !screenHidden(me, 'students') ? (
                <li>
                  <Link href="/students" className="flex items-center justify-between rounded-xl bg-white/10 px-3 py-2.5 hover:bg-white/15">
                    إضافة طالب جديد {Icon.arrow('h-4 w-4')}
                  </Link>
                </li>
              ) : null}
              {can(me, 'teacher_attendance.read') ? (
                <li>
                  <Link href="/attendance" className="flex items-center justify-between rounded-xl bg-white/10 px-3 py-2.5 hover:bg-white/15">
                    حضور المعلمين {Icon.arrow('h-4 w-4')}
                  </Link>
                </li>
              ) : null}
              <li>
                <Link href="/exams" className="flex items-center justify-between rounded-xl bg-white/10 px-3 py-2.5 hover:bg-white/15">
                  الاختبارات والتقييم {Icon.arrow('h-4 w-4')}
                </Link>
              </li>
            </ul>
          </section>
        </aside>
      </div>
    </div>
  );
}

interface Progress {
  progress: { current_juz: number; quarters_in_current_juz: number; juz_limit_quarters: number; total_new_quarters: number; total_review_quarters: number } | null;
  open_assignments: { id: string; quarters: number; note: string | null }[];
}

async function loadTeacherNextSession(supabase: Supabase, homeData: TeacherHomeData, now: Date) {
  const circleIds = homeData.circles.map((c) => c.id);
  // موعد الحلقة القادمة بتوقيت مركز كل حلقة
  if (!circleIds.length) return null;
  const dayBefore = isoDate(new Date(now.getTime() - 86_400_000));
  const [slots, off, zones] = await checkedAll([
    supabase.from('circle_schedule_slots').select('circle_id, weekday, valid_from, valid_to, start_time, end_time').in('circle_id', circleIds).or(`valid_to.is.null,valid_to.gte.${dayBefore}`),
    supabase.from('circle_cancellations').select('circle_id, work_date').in('circle_id', circleIds).gte('work_date', dayBefore),
    supabase.from('circles').select('id, centers(timezone)').in('id', circleIds),
  ]);
  const tz = new Map((zones.data ?? []).map((c) => [c.id as string, (c.centers as unknown as { timezone: string } | null)?.timezone ?? 'UTC']));
  const found = nextSession((slots.data ?? []) as SessionSlot[], (off.data ?? []) as { circle_id: string; work_date: string }[], tz, now);
  return found ? sessionLabel(found) : null;
}

// وقت الحضور بمنطقة مركز سجله، لا الخادم ولا جهاز المعلم (D151)
async function loadTeacherAttendanceTimezone(supabase: Supabase, attendance: TeacherDay['attendance'] | undefined) {
  if (!attendance) return 'UTC';
  const [center] = await checkedAll([supabase.from('centers').select('timezone').eq('id', attendance.center_id).maybeSingle()]);
  return center.data?.timezone ?? 'UTC';
}

async function loadTeacherSummaries(supabase: Supabase, homeData: TeacherHomeData, workDate: string, profile: Session['me']['profile']) {
  // رسالة «الإنجاز اليومي» لكل حلقة اليوم (D153، spec/64 §3)؛ وإن لم تنعقد حلقة اليوم فلحلقاته كلها
  const sumCircles = homeData.circles.some((c) => c.today) ? homeData.circles.filter((c) => c.today) : homeData.circles;
  if (!sumCircles.length) return [];
  const ids = sumCircles.map((c) => c.id);
  const [info, enr, sa, sw, acts] = await checkedAll([
    supabase.from('circles').select('id, name, group_note, type, gender, recording_mode, centers(name)').in('id', ids),
    supabase.from('enrollments').select('circle_id, student_id').in('circle_id', ids).eq('status', 'active').limit(10000),
    supabase.from('student_attendance').select('circle_id, status').in('circle_id', ids).eq('work_date', workDate).limit(10000),
    supabase.from('student_work').select('circle_id, kind, quarters').in('circle_id', ids).eq('work_date', workDate).is('voided_at', null).limit(10000),
    supabase.from('circle_activities').select('id, circle_id, kind, title').in('circle_id', ids).eq('date', workDate).in('status', ['approved', 'done_teacher', 'done']),
  ]);
  const actRows = (acts.data ?? []) as { id: string; circle_id: string; kind: string; title: string }[];
  const honorRows = actRows.some((a) => a.kind === 'honor')
    ? (((await supabase.from('activity_honorees').select('activity_id').in('activity_id', actRows.filter((a) => a.kind === 'honor').map((a) => a.id))).data ?? []) as { activity_id: string }[])
    : [];
  const sum = (cid: string, kind: string) =>
    ((sw.data ?? []) as { circle_id: string; kind: string; quarters: number }[]).filter((w) => w.circle_id === cid && w.kind === kind).reduce((n, w) => n + Number(w.quarters), 0);
  return ((info.data ?? []) as unknown as { id: string; name: string; group_note: string | null; type: string; gender: 'm' | 'f' | 'mixed'; recording_mode: string; centers: { name: string } | null }[])
    // spec/115: الدورة الأسبوعية بلا إنجاز يومي
    .filter((c) => !(c.type === 'course' && c.recording_mode === 'weekly'))
    .map((c) => ({ ...c, label: circleLabel(c.name, c.group_note) }))
    .sort((a, b) => a.label.localeCompare(b.label, 'ar'))
    .map((c) => ({
      // «الاسم - الفرعي» على الزر وفي نص الرسالة يميّز دورتين بالاسم نفسه (D223، D224)
      circle: c.label,
      text: dailySummaryText({
        date: workDate,
        type: c.type === 'course' ? 'course' : 'hifz',
        circle: c.label,
        circleGender: c.gender,
        center: c.centers?.name ?? '',
        teacher: profile.full_name,
        teacherGender: profile.gender,
        enrolled: new Set(((enr.data ?? []) as { circle_id: string; student_id: string }[]).filter((e) => e.circle_id === c.id).map((e) => e.student_id)).size,
        present: ((sa.data ?? []) as { circle_id: string; status: string }[]).filter((a) => a.circle_id === c.id && (a.status === 'present' || a.status === 'late')).length,
        newQuarters: sum(c.id, 'new_memorization'),
        reviewQuarters: sum(c.id, 'review'),
        readingQuarters: sum(c.id, 'reading'),
        tathbeetQuarters: sum(c.id, 'tathbeet'),
        activities: actRows.filter((a) => a.circle_id === c.id && a.kind !== 'honor').map((a) => a.title),
        honors: actRows.filter((a) => a.circle_id === c.id && a.kind === 'honor').map((a) => ({ title: a.title, count: honorRows.filter((h) => h.activity_id === a.id).length })),
      }),
    }));
}

// حلقات اليوم (حسب الجداول) وأسماء معلميها وأعداد طلابها وما سُجّل اليوم
async function loadCirclesToday(supabase: Supabase, dow: number, dateIso: string, includeDetails: boolean, centerIds: string[] | null) {
  const details = 'id, name, type, sub_code, group_note, centers(name), circle_teachers(kind, valid_to, profiles(full_name))';
  let circles: CircleToday[] = [];
  let scheduled = 0;
  const enrolled = new Map<string, number>();
  const worked = new Map<string, number>();

  let missing: string[];
  let listingPromise: PromiseLike<{ data: unknown }> | undefined;
  if (centerIds !== null) {
    const [listing, metrics] = await Promise.all([
      supabase.from('circles').select(`${details}, slots:circle_schedule_slots!inner(weekday)`)
        .in('center_id', centerIds).eq('active', true).eq('slots.weekday', dow)
        .lte('slots.valid_from', dateIso).or(`valid_to.is.null,valid_to.gte.${dateIso}`, { referencedTable: 'slots' })
        .order('name').throwOnError(),
      Promise.all(centerIds.map(async center => {
        const { data } = await supabase.rpc('stats_metrics', { p_center: center, p_from: dateIso, p_to: dateIso }).throwOnError();
        return (data as { circles: { circle_id: string; students: number; active_students: number }[] }).circles;
      })),
    ]);
    circles = listing.data as unknown as CircleToday[];
    for (const row of metrics.flat()) {
      enrolled.set(row.circle_id, row.students);
      worked.set(row.circle_id, row.active_students);
    }
    scheduled = circles.length;
    missing = circles.filter(c => !enrolled.has(c.id)).map(c => c.id);
  } else {
    const slots = await supabase.from('circle_schedule_slots').select('circle_id', { count: 'exact', head: !includeDetails })
      .is('valid_to', null).eq('weekday', dow).throwOnError();
    scheduled = slots.count ?? 0;
    missing = [...new Set((slots.data ?? []).map(s => s.circle_id as string))];
    if (missing.length) {
      listingPromise = supabase.from('circles').select(details).in('id', missing).eq('active', true).order('name').throwOnError();
    }
  }

  if (missing.length) {
    const [listing, registrations, work] = await checkedAll([
      listingPromise,
      supabase.from('enrollments').select('circle_id').in('circle_id', missing).eq('status', 'active'),
      supabase.from('student_work').select('circle_id, student_id').in('circle_id', missing).eq('work_date', dateIso).is('voided_at', null),
    ]);
    if (listing) circles = listing.data as CircleToday[];
    for (const row of registrations.data ?? []) enrolled.set(row.circle_id, (enrolled.get(row.circle_id) ?? 0) + 1);
    const students = new Map<string, Set<string>>();
    for (const row of work.data ?? []) students.set(row.circle_id, (students.get(row.circle_id) ?? new Set()).add(row.student_id));
    for (const [id, recorded] of students) worked.set(id, recorded.size);
  }
  return { scheduled, circles, enrolled, worked };
}

function FamilyDashboard({ session }: { session: Session }) {
  const { supabase, me } = session;
  return (
    <div className="space-y-6">
      <section className="relative overflow-hidden rounded-2xl border border-line bg-white p-6 shadow-card sm:p-8">
        <div className="pointer-events-none absolute -left-16 -top-16 h-64 w-64 rounded-full bg-gold/10 blur-3xl" aria-hidden="true" />
        <h1 className="text-2xl font-extrabold text-primary-container sm:text-3xl">السلام عليكم ورحمة الله، {me.profile.full_name}</h1>
        <p className="mt-2 font-display text-xl text-primary-container/80">«خَيْرُكُمْ مَنْ تَعَلَّمَ الْقُرْآنَ وَعَلَّمَهُ»</p>
        <div className="mt-4">
          <Link href="/exams" className={btnGold}>
            {Icon.exams('h-5 w-5')} نتائج الاختبارات
          </Link>
        </div>
      </section>
      <Suspense fallback={<p role="status">جارٍ تحميل تقدم الطالب…</p>}>
        <FamilyProgress supabase={supabase} />
      </Suspense>
      <Suspense fallback={<p role="status">جارٍ تحميل النتائج…</p>}>
        <FamilyResults supabase={supabase} />
      </Suspense>
    </div>
  );
}

async function FamilyProgress({ supabase }: { supabase: Supabase }) {
  const [{ data: kids }] = await checkedAll([
    supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').limit(10),
  ]);
  const progress = await Promise.all(
    (kids ?? []).map(async (k) => {
      const { data } = await supabase.rpc('get_student_progress', { p_student: k.id });
      return { id: k.id, name: (k.profiles as unknown as { full_name: string } | null)?.full_name ?? '—', p: (data ?? null) as Progress | null };
    }),
  );

  return (
    <>
      {progress.length ? (
        <div className="grid gap-4 md:grid-cols-2">
          {progress.map((k) => {
            const p = k.p?.progress;
            return (
              <Card key={k.id} title={k.name} accent>
                {p ? (
                  <div className="space-y-3 text-sm">
                    <div>
                      <div className="mb-1.5 flex justify-between">
                        <span className="font-bold text-primary-container">الجزء {p.current_juz}</span>
                        <span className="tabular-nums text-ink-muted">
                          {formatQuarters(p.quarters_in_current_juz)} من {formatQuarters(p.juz_limit_quarters)}
                        </span>
                      </div>
                      <Meter value={p.quarters_in_current_juz} max={p.juz_limit_quarters} label="تقدم الجزء" />
                    </div>
                    <div className="grid grid-cols-2 gap-2">
                      <div className="rounded-xl bg-ok-bg px-3 py-2">
                        <div className="text-xl font-extrabold text-ok-fg">{formatQuarters(p.total_new_quarters)}</div>
                        <div className="text-xs text-ink-muted">إجمالي الحفظ</div>
                      </div>
                      <div className="rounded-xl bg-navy-50 px-3 py-2">
                        <div className="text-xl font-extrabold text-primary-container">{formatQuarters(p.total_review_quarters)}</div>
                        <div className="text-xs text-ink-muted">إجمالي المراجعة</div>
                      </div>
                    </div>
                    {k.p!.open_assignments.length ? <p className="text-xs font-bold text-warn-fg">واجبات مفتوحة: {k.p!.open_assignments.length}</p> : null}
                    <Link href={`/students/${k.id}`} className="inline-flex items-center gap-1 text-sm font-bold text-primary-container hover:underline">
                      تفاصيل التقدم {Icon.arrow('h-4 w-4')}
                    </Link>
                  </div>
                ) : (
                  <p className="text-sm text-ink-muted">لا أعمال مسجَّلة بعد.</p>
                )}
              </Card>
            );
          })}
        </div>
      ) : null}
    </>
  );
}

async function FamilyResults({ supabase }: { supabase: Supabase }) {
  const [{ data: results }] = await checkedAll([
    supabase.from('exam_results').select('exam_id, total, grade, passed, exams(title), students(profiles!students_profile_id_fkey(full_name))').order('created_at', { ascending: false }).limit(5),
  ]);
  return (
      <Card title="آخر النتائج المعتمدة">
        {results?.length ? (
          <ul className="divide-y divide-line-soft">
            {results.map((r, i) => (
              <li key={i} className="flex flex-wrap items-center justify-between gap-2 py-3 text-sm">
                <span className="font-bold text-primary-container">
                  {(r.exams as unknown as { title: string } | null)?.title}
                  <span className="ms-2 text-xs font-normal text-ink-muted">{(r.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name}</span>
                </span>
                <span className="flex items-center gap-2">
                  <span className="text-lg font-extrabold tabular-nums text-primary-container">{r.total}</span> {r.grade}
                  <Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge>
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <Empty>لا نتائج معتمدة بعد.</Empty>
        )}
      </Card>
  );
}
