import { KindTag } from '@/components/CircleKind';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { EntityHero, TabBar } from '@/components/PageKit';
import { Badge, btnGhost, Card, Notice } from '@/components/ui';
import { reportStarts } from '@/lib/server/report-starts';
import { loadWorkHistory } from '@/lib/server/work-history';
import { requireSession } from '@/lib/server/session';
import { sessionDay } from '@/lib/server/session-day';
import { DAY_CUTOFF_HOUR, isNight, recordingDay, requestedDay } from '@/lib/recording-day';
import { SessionDayKeeper } from '@/components/SessionDayKeeper';
import { circleLabel } from '@/lib/circle-label';
import { circleHref } from '@/lib/circle-href';
import { CourseWeekBoard, loadCourseWeek, type CourseWeekData } from '../circles/[id]/day/CourseWeekBoard';
import type { DayStudent } from '../circles/[id]/day/StudentWork';
import { DailyReportShare } from '../circles/[id]/day/DailyReportShare';
import { AttendanceButton } from './AttendanceButton';
import { DayPicker } from './DayPicker';
import { RefreshStalePrefetch } from '@/components/RefreshStalePrefetch';
import { TeacherBoard, type HistoryItem } from './TeacherBoard';

interface TeacherDay {
  date: string;
  today: string;
  min_date: string;
  attendance: { status: string; entered_at: string } | null;
  work_enabled: boolean;
  circles: { id: string; name: string; note?: string | null; type: string; closed: boolean }[];
  cancelled_circles: { id: string; name: string; note?: string | null; reason: string }[];
}
/** spec/101: حلقات الرصد الأسبوعي وموعد تسجيلها (التذكير) */
interface WeeklyDue {
  circle_id: string;
  name: string;
  type: string;
  last_week_end: string | null;
  next_due: string;
  due: boolean;
  days_overdue: number;
}
interface CircleDay {
  circle: { id: string; name: string; type: string; center_id: string };
  date: string;
  scheduled: boolean;
  cancelled: boolean;
  closed: boolean;
  students: DayStudent[];
}

/** شاشة «يومي» للمعلم (إعادة هيكلة بطلب المالك، spec/32): ترويسة بالتاريخ، وخطوات اليوم، ومؤشرات الحلقة، ثم لوحة التسجيل كما هي. */
export default async function TodayPage({ searchParams }: { searchParams: Promise<{ circle?: string; date?: string; on?: string }> }) {
  const { circle, date, on } = await searchParams;
  const fetchedAt = Date.now();
  const { supabase, me } = await requireSession();
  if (!me.memberships.some((m) => m.role === 'teacher')) notFound();
  // يوم الجلسة: حتى 4:00 فجراً يبقى الرصد على يوم أمس ما لم يكتمل
  const current = recordingDay();
  const requestedDate = requestedDay(date, on, current) ?? (await sessionDay(supabase));
  const loadBoard = (id: string, workDate: string) =>
    supabase.rpc('list_circle_day', { p_circle: id, p_work_date: workDate });
  // The board RPC checks circle access and teacher attendance itself.
  const [{ data, error }, requestedBoard, weeklyRes] = await Promise.all([
    supabase.rpc('list_teacher_day', { p_date: requestedDate }),
    circle && requestedDate && /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(circle)
      ? loadBoard(circle, requestedDate)
      : null,
    supabase.rpc('my_weekly_due'),
  ]);
  const weekly = (weeklyRes.data ?? []) as WeeklyDue[];
  if (error) {
    if (error.message === 'forbidden' || error.message === 'validation_failed') notFound();
    throw new Error(error.message);
  }
  const day = data as TeacherDay;
  const active = day.circles.find((c) => c.id === circle) ?? day.circles[0] ?? null;

  // spec/115: الدورة الأسبوعية تُسجَّل هنا بشاشة أسبوعها
  const activeWeekly = active?.type === 'course' && weekly.some((w) => w.circle_id === active.id);
  let courseWeek: CourseWeekData | null = null;
  let board: CircleDay | null = null;
  let centerName = '';
  let history: Record<string, HistoryItem[]> = {};
  let starts: Record<string, { surah: number; ayah: number; after: string; label: string }> = {};
  if (active && activeWeekly && day.work_enabled) {
    const [cw, circleRow] = await Promise.all([loadCourseWeek(supabase, active.id, null), supabase.from('circles').select('centers(name)').eq('id', active.id).maybeSingle()]);
    courseWeek = cw;
    centerName = (circleRow.data?.centers as unknown as { name: string } | null)?.name ?? '';
  } else if (active && day.work_enabled) {
    const res = requestedBoard && active.id === circle && day.date === requestedDate
      ? requestedBoard
      : await loadBoard(active.id, day.date);
    if (res.error) throw new Error(res.error.message);
    board = res.data as CircleDay;
    if (board.students.length) {
      const course = active.type === 'course';
      const [center, previousWork, reportHints] = await Promise.all([
        supabase.from('centers').select('name').eq('id', board.circle.center_id).maybeSingle(),
        course ? {} : loadWorkHistory(supabase, active.id, board.students, day.date),
        course ? {} : reportStarts(supabase, active.id),
      ]);
      centerName = center.data?.name ?? '';
      history = previousWork;
      starts = reportHints;
    }
  }

  const isCourse = active?.type === 'course';
  const dateLabel = new Date(day.date).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  const isToday = day.date === day.today;
  // المضي في جلسة عبرت منتصف الليل
  const night = isNight(current, day.today) && day.date === current && day.work_enabled;
  const todayLabel = new Date(day.today).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long' });
  // تاريخ وُضع تلقائياً يسقط ببداية يوم رصد جديد؛ واختيار المعلم لتاريخ يبقى
  const auto = !date || on ? `&on=${current}` : '';

  // أرقام اليوم للحلقة المختارة
  const students = board?.students ?? [];
  const attended = students.filter((s) => s.attendance).length;
  const worked = students.filter((s) => s.work.length).length;
  // خطوات اليوم: إقرار الحضور ثم حضور الطلاب ثم الأعمال
  const steps: [string, boolean][] = [
    ['إقرار حضورك', day.work_enabled],
    activeWeekly ? ['تسجيل الأسبوع', !!courseWeek?.week.recorded] : ['حضور الطلاب', !!students.length && attended === students.length],
    ...(isCourse ? [] : ([['أعمال الطلاب', !!students.length && worked === students.length]] as [string, boolean][])),
  ];
  const firstOpen = steps.findIndex(([, ok]) => !ok);

  return (
    <div className="space-y-5">
      <RefreshStalePrefetch key={`${day.date}/${active?.id ?? ''}`} fetchedAt={fetchedAt} />
      <SessionDayKeeper date={day.date} on={current} />
      <EntityHero
        back={{ href: '/', label: 'الرئيسية' }}
        title={activeWeekly ? 'تسجيل أسبوع الدورة' : isCourse ? 'حضور الدورة اليومي' : 'الحفظ والمراجعة اليومية'}
        meta={
          <>
            {active ? <KindTag type={active.type} /> : null}
            <span>المعلم: {me.profile.full_name}</span>
            <span>{dateLabel}</span>
            {!isToday && !night ? <span className="font-bold text-gold-300">تسجيل ليوم سابق</span> : null}
          </>
        }
        actions={
          <div className="rounded-xl bg-white/10 p-2">
            <DayPicker date={day.date} min={day.min_date} max={day.today} circle={active?.id} />
          </div>
        }
      />

      {night ? (
        <section className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-gold bg-gold-soft p-4" aria-label="جلسة بعد منتصف الليل">
          <p className="text-sm text-ink">
            <b className="text-navy">تُكمل رصد {dateLabel}.</b> ما تسجّله يُحفظ على هذا اليوم حتى {DAY_CUTOFF_HOUR}:00 فجراً.
          </p>
          <Link href={`/today?date=${day.today}&on=${current}`} className={btnGhost}>ابدأ {todayLabel}</Link>
        </section>
      ) : null}

      {weekly.length ? (
        <section className="space-y-2 rounded-2xl border border-gold/40 bg-gold-soft p-4" aria-label="الرصد الأسبوعي">
          <h2 className="text-sm font-extrabold text-navy">الرصد الأسبوعي</h2>
          <ul className="space-y-1.5">
            {weekly.map((w) => (
              <li key={w.circle_id} className="flex flex-wrap items-center gap-2 text-sm">
                <KindTag type={w.type} />
                <b className="text-navy">{w.name}</b>
                {w.due ? (
                  <Badge tone={w.days_overdue ? 'red' : 'gold'}>{w.days_overdue ? `متأخر ${w.days_overdue} يوماً` : 'حان موعد تسجيل الأسبوع'}</Badge>
                ) : (
                  <span className="text-ink-muted">التسجيل التالي في {w.next_due}</span>
                )}
                <Link href={circleHref({ id: w.circle_id, type: w.type }, '/day')} className="ms-auto font-bold text-gold-700 underline">
                  {w.due ? 'سجّل الأسبوع' : 'عرض الأسبوع'}
                </Link>
              </li>
            ))}
          </ul>
        </section>
      ) : null}

      {day.circles.length ? (
        <ol className="flex flex-wrap items-center gap-2 rounded-2xl border border-line bg-white p-3 shadow-card">
          {steps.map(([label, ok], i) => (
            <li key={label} className="flex items-center gap-2">
              {i ? <span className="h-px w-6 bg-line" aria-hidden="true" /> : null}
              <span className={`flex h-7 w-7 items-center justify-center rounded-full text-xs font-extrabold ${ok ? 'bg-navy text-gold-300' : i === firstOpen ? 'bg-gold-gradient text-navy-900' : 'border border-line bg-navy-50 text-ink-muted'}`}>{ok ? '✓' : i + 1}</span>
              <span className={`text-sm font-bold ${i === firstOpen ? 'text-navy' : 'text-ink-muted'}`}>{label}</span>
            </li>
          ))}
        </ol>
      ) : null}

      {day.circles.length > 1 ? (
        <TabBar base="/today" tabs={day.circles.map((c) => [`${c.id}&date=${day.date}${auto}`, circleLabel(c.name, c.note)] as const)} current={`${active?.id}&date=${day.date}${auto}`} label="حلقاتي" param="circle" prefetch={day.work_enabled && day.circles.length <= 4 ? true : undefined} />
      ) : null}

      {!day.circles.length ? (
        <Card>
          <Notice>ليس لك حلقة منعقدة مجدولة في هذا اليوم، فلا يلزم إقرار حضور. اختر يوماً آخر من الأعلى إن لزم.</Notice>
          {day.cancelled_circles.map((c) => (
            <p key={c.id} className="mt-3 text-sm text-ink-muted">
              <Badge tone="gray">لم تنعقد</Badge> {circleLabel(c.name, c.note)}: {c.reason}. هذا لا يُعدّ غياباً منك.
            </p>
          ))}
        </Card>
      ) : !day.work_enabled ? (
        <section className="rounded-2xl border-2 border-gold bg-gold-soft p-6 text-center">
          <h2 className="text-xl font-extrabold text-navy">ابدأ بإقرار حضورك</h2>
          <p className="mx-auto mt-2 max-w-xl text-sm text-ink">تظهر أسماء الطلاب ويُسجَّل لهم بعد إقرارك بحضورك يوم {dateLabel}. يُقَرّ مرة واحدة في اليوم مهما تعددت حلقاتك.</p>
          <div className="mt-4 flex justify-center">
            <AttendanceButton date={day.date} label="أُقرّ بحضوري في هذا اليوم" />
          </div>
        </section>
      ) : courseWeek && active ? (
        <CourseWeekBoard circleId={active.id} data={courseWeek} center={centerName} teacher={me.profile.full_name} />
      ) : board ? (
        <>
          {board.closed ? <Notice>اليوم أُغلق إدارياً: التسجيل والتعديل فيه للإدارة فقط.</Notice> : null}
          {!board.scheduled || board.cancelled ? <Notice>لا تُسجَّل أعمال: الحلقة {board.cancelled ? 'لم تنعقد' : 'غير مجدولة'} في هذا اليوم.</Notice> : null}
          <TeacherBoard key={`${active!.id}/${board.date}`} circleType={active!.type} circleId={active!.id} date={board.date} disabled={board.closed || !board.scheduled || board.cancelled} students={board.students} history={history} starts={starts} />
          {board.students.length ? (
            <div className="flex flex-wrap items-center justify-center gap-3 rounded-2xl border border-line bg-white px-4 py-3 shadow-card">
              <span className="text-sm text-ink-muted">بعد الانتهاء من التسجيل:</span>
              <DailyReportShare circleId={active!.id} date={board.date} center={centerName} teacher={me.profile.full_name} />
            </div>
          ) : null}
          {isCourse ? null : (
            <p className="text-center text-xs text-ink-muted">
              لتعديل عمل مسجَّل أو إلغائه، أو تأكيد ختم القرآن:{' '}
              <Link href={`/circles/${active!.id}/day`} className="font-bold text-navy hover:underline">شاشة الحلقة التفصيلية</Link>
            </p>
          )}
        </>
      ) : null}
    </div>
  );
}
