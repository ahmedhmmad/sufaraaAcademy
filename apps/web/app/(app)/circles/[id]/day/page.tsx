import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Icon } from '@/components/icons';
import { Badge, Card, Empty, Notice } from '@/components/ui';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { AttendanceButton } from '../../../today/AttendanceButton';
import { DayAdmin } from './DayAdmin';
import { MarkAllPresent } from './MarkAllPresent';
import { CourseAttendance } from './CourseStudent';
import { StudentWork, type DayStudent } from './StudentWork';

interface CircleDay {
  circle: { id: string; name: string; type: string; center_id: string };
  date: string;
  scheduled: boolean;
  cancelled: boolean;
  closed: boolean;
  attendance_required?: boolean;
  students: DayStudent[];
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export default async function CircleDayPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ date?: string }>;
}) {
  const { id } = await params;
  const { date } = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data, error } = await supabase.rpc('list_circle_day', { p_circle: id, p_work_date: date && DATE_RE.test(date) ? date : null });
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

  const [{ data: teachers }, { data: center }, closuresRes] = await Promise.all([
    supabase.from('circle_teachers').select('kind, profiles(full_name)').eq('circle_id', id).is('valid_to', null).order('kind'),
    supabase.from('centers').select('name').eq('id', centerId).maybeSingle(),
    canClose
      ? supabase.from('day_closures').select('id, circle_id, reason').eq('center_id', centerId).eq('work_date', day.date).is('reopened_at', null)
      : Promise.resolve({ data: [] as { id: string; circle_id: string | null; reason: string }[], error: null }),
  ]);
  if (closuresRes.error) throw new Error(closuresRes.error.message);
  const closures = closuresRes.data ?? [];
  const main = (teachers ?? []).find((t) => t.kind === 'main');
  const mainName = (main?.profiles as unknown as { full_name: string } | null)?.full_name;

  const open = day.scheduled && !day.cancelled;
  const count = (s: string) => day.students.filter((x) => x.attendance?.status === s).length;
  const recorded = day.students.filter((x) => x.attendance).length;
  const quartersToday = day.students.reduce((sum, s) => sum + s.work.filter((w) => w.kind !== 'new_assignment').reduce((a, w) => a + w.quarters, 0), 0);
  const unrecorded = day.students.filter((s) => !s.attendance);
  const live = open && !day.closed;
  const isCourse = day.circle.type === 'course';

  return (
    <>
      {/* ترويسة الحلقة */}
      <section className="relative overflow-hidden rounded-3xl bg-navy-gradient p-6 text-white shadow-lift sm:p-8">
        <div className="pointer-events-none absolute -left-10 -top-10 h-56 w-56 rounded-full bg-gold/20 blur-3xl" aria-hidden="true" />
        <div className="relative flex flex-col gap-6 lg:flex-row lg:items-end lg:justify-between">
          <div className="min-w-0">
            <div className="mb-3 flex flex-wrap items-center gap-2">
              {live ? (
                <span className="inline-flex h-7 items-center gap-2 rounded-full bg-emerald-500/15 px-3 text-xs font-bold text-emerald-300 ring-1 ring-emerald-400/30">
                  <span className="h-2 w-2 animate-pulse rounded-full bg-emerald-400" /> الحلقة جارية الآن
                </span>
              ) : (
                <span className="inline-flex h-7 items-center rounded-full bg-white/10 px-3 text-xs font-bold text-white/80">{day.cancelled ? 'لم تنعقد' : day.closed ? 'اليوم مغلق إدارياً' : 'غير مجدولة في هذا اليوم'}</span>
              )}
              <span className="inline-flex h-7 items-center gap-1.5 rounded-full bg-white/10 px-3 text-xs font-bold text-white/90">
                {Icon.user('h-3.5 w-3.5')} الحضور: {recorded} / {day.students.length}
              </span>
              <span className="inline-flex h-7 items-center rounded-full bg-white/10 px-3 text-xs tabular-nums text-white/80">{day.date}</span>
            </div>
            <h1 className="font-display text-4xl font-bold leading-tight sm:text-5xl">{day.circle.name}</h1>
            <p className="mt-3 text-sm text-white/75">
              {mainName ? `المعلم: ${mainName}` : 'لم يُعيَّن معلم رئيسي'}
              {center?.name ? ` · ${center.name}` : ''}
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {open && unrecorded.length ? <MarkAllPresent circleId={id} date={day.date} studentIds={unrecorded.map((s) => s.student_id)} dark /> : null}
            <Link href={`/circles/${id}`} className="inline-flex h-11 items-center gap-2 rounded-xl border border-white/30 px-4 text-sm font-bold text-white hover:bg-white/10">
              صفحة الحلقة
            </Link>
            {canPast ? (
              <form method="get" className="flex items-center gap-2 rounded-xl bg-white/10 px-2 py-1.5">
                <label className="sr-only" htmlFor="day-date">
                  اليوم
                </label>
                <input id="day-date" name="date" type="date" defaultValue={day.date} className="h-9 rounded-lg border-0 bg-white px-2 text-sm text-ink" />
                <button type="submit" className="h-9 rounded-lg bg-gold-gradient px-3 text-sm font-bold text-navy-900">
                  عرض
                </button>
              </form>
            ) : null}
          </div>
        </div>
      </section>

      <div className="mt-6 grid gap-6 xl:grid-cols-[1fr_21rem]">
        <div className="space-y-5">
          {!open ? <Notice>{isCourse ? 'لا يُسجَّل حضور' : 'لا تُسجَّل أعمال'}: {day.cancelled ? 'الحلقة لم تنعقد في هذا اليوم.' : 'اليوم ليس من أيام انعقاد الحلقة.'}</Notice> : null}
          {day.closed ? <Notice>اليوم أُغلق إدارياً: التسجيل والتعديل فيه للإدارة فقط.</Notice> : null}

          {day.students.length ? (
            day.students.map((s) =>
              isCourse ? (
                <Card key={s.student_id}>
                  <div className="mb-4 flex items-center gap-3">
                    <span className="ui-avatar flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-navy-gradient text-lg font-extrabold text-gold-300" aria-hidden="true">
                      {s.name.trim().charAt(0)}
                    </span>
                    <h2 className="min-w-0 truncate text-lg font-extrabold text-primary-container">{s.name}</h2>
                  </div>
                  <CourseAttendance circleId={id} date={day.date} student={s} disabled={!open} />
                </Card>
              ) : (
                <StudentWork key={s.student_id} circleId={id} date={day.date} student={s} canConfirmJuz disabled={!open} />
              ),
            )
          ) : (
            <Card>
              <Empty>لا طلاب مسجَّلون في الحلقة في هذا اليوم.</Empty>
            </Card>
          )}
        </div>

        <aside className="space-y-5 xl:sticky xl:top-20 xl:self-start">
          <Card title="نبض الحلقة اللحظي">
            <div className="grid grid-cols-2 gap-2.5">
              <div className="rounded-xl border border-ok-bd bg-ok-bg px-3 py-3 text-center">
                <div className="text-3xl font-extrabold tabular-nums text-ok-fg">{count('present')}</div>
                <div className="text-xs font-bold text-ok-fg">حاضر</div>
              </div>
              <div className="rounded-xl border border-warn-bd bg-warn-bg px-3 py-3 text-center">
                <div className="text-3xl font-extrabold tabular-nums text-warn-fg">{count('late')}</div>
                <div className="text-xs font-bold text-warn-fg">متأخر</div>
              </div>
              <div className="rounded-xl border border-bad-bd bg-bad-bg px-3 py-3 text-center">
                <div className="text-3xl font-extrabold tabular-nums text-bad-fg">{count('absent')}</div>
                <div className="text-xs font-bold text-bad-fg">غائب</div>
              </div>
              <div className="rounded-xl border border-info-bd bg-info-bg px-3 py-3 text-center">
                <div className="text-3xl font-extrabold tabular-nums text-info-fg">{count('excused')}</div>
                <div className="text-xs font-bold text-info-fg">معذور</div>
              </div>
            </div>
            {isCourse ? null : (
              <div className="mt-4 rounded-2xl bg-primary p-4 text-white">
                <div className="text-xs text-white/70">إجمالي ما سُجّل اليوم (حفظ ومراجعة)</div>
                <div className="mt-1 text-3xl font-extrabold text-gold-300">{formatQuarters(quartersToday)}</div>
              </div>
            )}
            {unrecorded.length ? <p className="mt-3 text-xs text-ink-muted">لم يُسجَّل حضور {unrecorded.length} طالب بعد.</p> : <p className="mt-3 flex items-center gap-1 text-xs font-bold text-ok-fg">{Icon.check('h-4 w-4')} سُجّل حضور كل الطلاب.</p>}
          </Card>
          {canClose ? <DayAdmin centerId={centerId} circleId={id} date={day.date} closures={closures} /> : null}
          <Badge tone="gray">يُحفظ كل تعديل بقيمته السابقة والجديدة في السجل</Badge>
        </aside>
      </div>
    </>
  );
}
