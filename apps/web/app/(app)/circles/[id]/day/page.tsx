import { circleLabel } from '@/lib/circle-label';
import { enforceCircleRoute } from '@/lib/server/circle-route';
import { circleHref } from '@/lib/circle-href';
import { KindTag } from '@/components/CircleKind';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Icon } from '@/components/icons';
import { Badge, Card, Empty, Notice } from '@/components/ui';
import { EntityHero, TabBar } from '@/components/PageKit';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { requireSession } from '@/lib/server/session';
import { sessionDay } from '@/lib/server/session-day';
import { recordingDay, requestedDay } from '@/lib/recording-day';
import { SessionDayKeeper } from '@/components/SessionDayKeeper';
import { UUID_RE } from '@/lib/uuid';
import { AttendanceButton } from '../../../today/AttendanceButton';
import { DayAdmin } from './DayAdmin';
import { MarkAllPresent } from './MarkAllPresent';
import { CircleActivity } from './Activity';
import { DailyReportShare } from './DailyReportShare';
import { CourseAttendance } from './CourseStudent';
import { CourseWeekBoard, loadCourseWeek } from './CourseWeekBoard';
import { type DayStudent } from './StudentWork';
import { TeacherBoard } from '../../../today/TeacherBoard';
import { reportStarts } from '@/lib/server/report-starts';
import { loadWorkHistory } from '@/lib/server/work-history';
import { EnrollmentStateBadge, EnrollmentStateButton } from '@/components/EnrollmentState';
import { attendanceBlocked } from '@/lib/enrollment-state';
import type { WeekInfo } from '@/components/WeeklyAttendance';
import { weekLabel } from '@/lib/week-label';

interface CircleDay {
  circle: { id: string; name: string; note?: string | null; type: string; center_id: string };
  date: string;
  scheduled: boolean;
  cancelled: boolean;
  closed: boolean;
  attendance_required?: boolean;
  /** spec/101: الرصد الأسبوعي */
  recording_mode?: 'daily' | 'weekly';
  week?: WeekInfo | null;
  students: DayStudent[];
}

/** شاشة الحلقة اليومية (إعادة هيكلة بطلب المالك، spec/32): ترويسة، ونبض الحلقة أعلى الصفحة، وتصفية الطلاب، وأدوات الإدارة مطوية. */
export default async function CircleDayPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ date?: string; show?: string; on?: string }>;
}) {
  const { id } = await params;
  const { date, show, on } = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  // يوم الجلسة: حتى 4:00 فجراً يبقى رصد المعلم على يوم أمس ما لم يكتمل
  const current = recordingDay();
  const picked = requestedDay(date, on, current);
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  const { data, error } = await supabase.rpc('list_circle_day', { p_circle: id, p_work_date: picked ?? (isTeacher ? await sessionDay(supabase) : null) });
  if (error) {
    if (error.message === 'forbidden' || error.message === 'not_found') notFound();
    throw new Error(error.message);
  }
  const day = data as CircleDay;
  if (day.attendance_required) {
    return (
      <Card title="إقرار الحضور مطلوب">
        <div className="space-y-3">
          <p className="text-sm text-ink-muted">
            لا تظهر لك طلاب حلقة «{day.circle.name}» ولا يُسجَّل تقدمهم قبل إقرارك بحضورك في يوم {day.date}. الإقرار هو الخطوة الأولى.
          </p>
          <AttendanceButton date={day.date} label="أُقرّ بحضوري في هذا اليوم" />
          <Link href={`/today?date=${day.date}`} className="block text-sm font-bold text-primary-container hover:underline">
            اختيار يوم آخر من شاشة اليوم
          </Link>
        </div>
      </Card>
    );
  }
  const centerId = day.circle.center_id;
  const canPast = can(me, 'work.record_past_day', centerId);
  const canClose = can(me, 'work.close_day', centerId);

  const [{ data: teachers }, { data: center }, closuresRes, { data: dayActivity }] = await Promise.all([
    supabase.from('circle_teachers').select('kind, profiles(full_name)').eq('circle_id', id).is('valid_to', null).order('kind'),
    supabase.from('centers').select('name').eq('id', centerId).maybeSingle(),
    canClose
      ? supabase.from('day_closures').select('id, circle_id, reason').eq('center_id', centerId).eq('work_date', day.date).is('reopened_at', null)
      : Promise.resolve({ data: [] as { id: string; circle_id: string | null; reason: string }[], error: null }),
    // D246: نشاط الحلقة لليوم
    supabase.from('circle_day_activities').select('text').eq('circle_id', id).eq('work_date', day.date).maybeSingle(),
  ]);
  const circleActivity = (dayActivity as { text: string } | null)?.text ?? null;
  if (closuresRes.error) throw new Error(closuresRes.error.message);
  const closures = closuresRes.data ?? [];
  // التحفيظ: لوحة التسجيل الكاملة نفسها التي في «اليوم» للمعلم (من سورة/آية إلى سورة/آية، والبداية المقترحة، والسجل)
  const [history, starts] = day.circle.type === 'course' ? [{}, {}] : await Promise.all([loadWorkHistory(supabase, id, day.students, day.date), reportStarts(supabase, id)]);
  const main = (teachers ?? []).find((t) => t.kind === 'main');
  const mainName = (main?.profiles as unknown as { full_name: string } | null)?.full_name;

  await enforceCircleRoute(day.circle.type);
  const open = day.scheduled && !day.cancelled;
  const count = (s: string) => day.students.filter((x) => x.attendance?.status === s).length;
  const quartersToday = day.students.reduce((sum, s) => sum + s.work.filter((w) => w.kind !== 'new_assignment').reduce((a, w) => a + w.quarters, 0), 0);
  const unrecorded = day.students.filter((s) => !s.attendance);
  const live = open && !day.closed;
  const isCourse = day.circle.type === 'course';
  const worked = day.students.filter((s) => s.work.length).length;
  const week = day.recording_mode === 'weekly' ? (day.week ?? null) : null;
  // spec/115: الدورة الأسبوعية لها شاشتها (الدروس والسورة ثم حضور الأسبوع)، والخادم يحدد أسبوعها
  const courseWeek = isCourse && week ? await loadCourseWeek(supabase, id, canPast && !on ? picked : null) : null;
  const weekDone = day.students.filter((s) => s.weekly).length;

  // تصفية القائمة الطويلة: الكل، أو من بقي، أو من يحتاج متابعة
  const needsFollow = (s: DayStudent) => !!s.progress?.juz_completion_pending || s.open_assignments.length > 0;
  const pending = (s: DayStudent) => week ? !s.weekly : !s.attendance || (!isCourse && !s.work.length && s.attendance.status !== 'absent');
  const FILTERS = [
    ['all', `الكل (${day.students.length})`],
    ['pending', `لم يكتمل (${day.students.filter(pending).length})`],
    ...(isCourse ? [] : [['follow', `يحتاجون متابعة (${day.students.filter(needsFollow).length})`]]),
  ] as [string, string][];
  const auto = !week && (!date || on) ? `&on=${current}` : '';
  const filter = FILTERS.some(([k]) => k === show) ? show! : 'all';
  const shown = day.students.filter((s) => (filter === 'pending' ? pending(s) : filter === 'follow' ? needsFollow(s) : true));

  return (
    <div className="space-y-5">
      {week ? null : <SessionDayKeeper date={day.date} on={current} />}
      <EntityHero
        compact
        back={{ href: circleHref(day.circle), label: 'صفحة الحلقة' }}
        title={circleLabel(day.circle.name, day.circle.note)}
        meta={
          <>
            <KindTag type={day.circle.type} />
            <span>{mainName ? `المعلم: ${mainName}` : 'لم يُعيَّن معلم رئيسي'}</span>
            {center?.name ? <span>{center.name}</span> : null}
            {week ? (
              <span className="font-bold text-gold-300">رصد الأسبوع {weekLabel(courseWeek?.week ?? week)}</span>
            ) : (
              <span className="tabular-nums">{new Date(`${day.date}T12:00:00Z`).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'UTC' })}</span>
            )}
          </>
        }
        badges={
          week ? (
            <Badge tone="amber">رصد أسبوعي</Badge>
          ) : live ? (
            <span className="inline-flex h-7 items-center gap-2 rounded-full bg-emerald-500/15 px-3 text-xs font-bold text-emerald-300 ring-1 ring-emerald-400/30">
              <span className="h-2 w-2 animate-pulse rounded-full bg-emerald-400" /> الحلقة جارية
            </span>
          ) : (
            <Badge tone="gray">{day.cancelled ? 'لم تنعقد' : day.closed ? 'اليوم مغلق إدارياً' : 'غير مجدولة في هذا اليوم'}</Badge>
          )
        }
        actions={
          <div className="flex flex-wrap items-center gap-2">
            {day.students.length && !courseWeek ? <DailyReportShare circleId={id} date={day.date} center={center?.name ?? ''} teacher={mainName ?? ''} dark /> : null}
            {!week && open && unrecorded.length ? <MarkAllPresent circleId={id} date={day.date} studentIds={unrecorded.filter((s) => !attendanceBlocked(s)).map((s) => s.student_id)} dark /> : null}
            {canPast ? (
              <form method="get" className="flex items-center gap-2 rounded-xl bg-white/10 px-2 py-1.5">
                <label className="sr-only" htmlFor="day-date">اليوم</label>
                <input id="day-date" name="date" type="date" defaultValue={day.date} className="h-9 rounded-lg border-0 bg-white px-2 text-sm text-ink" />
                <button type="submit" className="h-9 rounded-lg bg-gold-gradient px-3 text-sm font-bold text-navy-900">عرض</button>
              </form>
            ) : null}
          </div>
        }
      />

      {/* نبض الحلقة: أعلى الصفحة ليظهر على الجوال أيضاً */}
      {courseWeek ? null : week ? (
        <p className="flex flex-wrap gap-x-5 gap-y-1 rounded-2xl border border-line bg-white px-4 py-3 text-sm text-ink shadow-card">
          <span>سُجّل أسبوعهم: <b className="tabular-nums text-navy">{weekDone}</b> من {day.students.length}</span>
          {isCourse ? null : <span>سُجّل إنجازهم: <b className="tabular-nums text-navy">{worked}</b> من {day.students.length}</span>}
          {isCourse || !quartersToday ? null : <span>مجموع الأسبوع: <b className="text-navy">{formatQuarters(quartersToday)}</b></span>}
          <span className="text-ink-muted">{week.last_week_end ? `آخر أسبوع سابق انتهى في ${week.last_week_end}` : 'أول أسبوع يُسجَّل'}</span>
        </p>
      ) : (
      <p className="flex flex-wrap gap-x-5 gap-y-1 rounded-2xl border border-line bg-white px-4 py-3 text-sm text-ink shadow-card">
        <span>الحاضرون: <b className="tabular-nums text-ok-fg">{count('present')}</b> من {day.students.length}</span>
        <span>الغائبون: <b className="tabular-nums text-bad-fg">{count('absent')}</b></span>
        {unrecorded.length ? <span>لم يُسجَّل حضورهم: <b className="tabular-nums text-warn-fg">{unrecorded.length}</b></span> : null}
        {isCourse ? null : <span>سُجّل حفظهم: <b className="tabular-nums text-navy">{worked}</b> من {day.students.length}</span>}
        {isCourse || !quartersToday ? null : <span>مجموع اليوم: <b className="text-navy">{formatQuarters(quartersToday)}</b></span>}
      </p>
      )}

      {!open ? <Notice>{isCourse ? 'لا يُسجَّل حضور' : 'لا تُسجَّل أعمال'}: {day.cancelled ? 'الحلقة لم تنعقد في هذا اليوم.' : 'اليوم ليس من أيام انعقاد الحلقة.'}</Notice> : null}
      {day.closed ? <Notice>اليوم أُغلق إدارياً: التسجيل والتعديل فيه للإدارة فقط.</Notice> : null}

      {courseWeek ? (
        <CourseWeekBoard circleId={id} data={courseWeek} center={center?.name ?? ''} teacher={mainName ?? ''} />
      ) : day.students.length && !isCourse ? (
        <TeacherBoard key={day.date} circleType={day.circle.type} circleId={id} date={day.date} disabled={!open} students={day.students} history={history} starts={starts} canConfirmJuz bulkAttendance={false} week={week} circleActivity={circleActivity} />
      ) : day.students.length ? (
        <>
          {open ? <CircleActivity key={circleActivity ?? ''} circleId={id} date={day.date} students={day.students} existing={circleActivity} disabled={!open} /> : null}
          <TabBar base={circleHref(day.circle, '/day')} tabs={FILTERS.map(([k, l]) => [`${k}&date=${day.date}${auto}`, l] as const)} current={`${filter}&date=${day.date}${auto}`} label="تصفية الطلاب" param="show" />
          <div className="space-y-4">
            {shown.length ? (
              shown.map((s) =>
                isCourse ? (
                  <Card key={s.student_id}>
                    <div className="mb-4 flex items-center gap-3">
                      <span className="ui-avatar flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-navy-gradient text-lg font-extrabold text-gold-300" aria-hidden="true">{s.name.trim().charAt(0)}</span>
                      <h2 className="min-w-0 truncate text-lg font-extrabold text-navy">{s.name}</h2>
                      <EnrollmentStateBadge s={s} />
                    </div>
                    {s.enrollment_id ? <EnrollmentStateButton enrollmentId={s.enrollment_id} current={s} studentName={s.name} /> : null}
                    <CourseAttendance circleId={id} date={day.date} student={s} disabled={!open} />
                  </Card>
                ) : null,
              )
            ) : (
              <p className="flex items-center justify-center gap-1 rounded-2xl bg-ok-bg py-6 text-sm font-bold text-ok-fg">{Icon.check('h-4 w-4')} لا أحد في هذه القائمة.</p>
            )}
          </div>
        </>
      ) : (
        <Empty>لا طلاب مسجَّلون في الحلقة في هذا اليوم.</Empty>
      )}

      {canClose ? (
        <details className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <summary className="cursor-pointer text-sm font-bold text-navy">إغلاق اليوم أو إلغاء الانعقاد (للإدارة)</summary>
          <div className="mt-4">
            <DayAdmin centerId={centerId} circleId={id} date={day.date} closures={closures} />
          </div>
        </details>
      ) : null}
      <p className="text-center text-xs text-ink-muted">يُحفظ كل تعديل بقيمته السابقة والجديدة في السجل.</p>
    </div>
  );
}
