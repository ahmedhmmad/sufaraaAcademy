import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Icon } from '@/components/icons';
import { Badge, Card, Notice } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import type { DayStudent } from '../circles/[id]/day/StudentWork';
import { AttendanceButton } from './AttendanceButton';
import { DayPicker } from './DayPicker';
import { TeacherBoard, type HistoryItem } from './TeacherBoard';

interface TeacherDay {
  date: string;
  today: string;
  min_date: string;
  attendance: { status: string; entered_at: string } | null;
  work_enabled: boolean;
  circles: { id: string; name: string; type: string; closed: boolean }[];
  cancelled_circles: { id: string; name: string; reason: string }[];
}
interface CircleDay {
  circle: { id: string; name: string; type: string; center_id: string };
  date: string;
  scheduled: boolean;
  cancelled: boolean;
  closed: boolean;
  students: DayStudent[];
}

export default async function TodayPage({ searchParams }: { searchParams: Promise<{ circle?: string; date?: string }> }) {
  const { circle, date } = await searchParams;
  const { supabase, me } = await requireSession();
  if (!me.memberships.some((m) => m.role === 'teacher')) notFound();
  const { data, error } = await supabase.rpc('list_teacher_day', { p_date: date && /^d{4}-d{2}-d{2}$/.test(date) ? date : null });
  if (error) {
    if (error.message === 'forbidden' || error.message === 'validation_failed') notFound();
    throw new Error(error.message);
  }
  const day = data as TeacherDay;
  const active = day.circles.find((c) => c.id === circle) ?? day.circles[0] ?? null;

  let board: CircleDay | null = null;
  const history: Record<string, HistoryItem[]> = {};
  if (active && day.work_enabled) {
    const res = await supabase.rpc('list_circle_day', { p_circle: active.id, p_work_date: day.date });
    if (res.error) throw new Error(res.error.message);
    board = res.data as CircleDay;
    // السجل السابق لكل طالب (آخر 5 أيام عمل مسجَّلة، دون اليوم الحالي)
    const ids = board.students.map((s) => s.student_id);
    if (ids.length) {
      const { data: rows, error: hErr } = await supabase
        .from('student_work')
        .select('student_id, work_date, kind, quarters, note, start_idx, end_idx')
        .in('student_id', ids)
        .is('voided_at', null)
        .lt('work_date', day.date)
        .order('work_date', { ascending: false })
        .limit(ids.length * 12);
      if (hErr) throw new Error(hErr.message);
      for (const r of rows ?? []) {
        const list = (history[r.student_id] ??= []);
        if (list.length < 12) list.push({ date: r.work_date, kind: r.kind, quarters: r.quarters, note: r.note, start: r.start_idx, end: r.end_idx });
      }
    }
  }

  const isCourse = active?.type === 'course';
  const pageTitle = isCourse ? 'سجل الحضور اليومي' : 'سجل الحفظ والمراجعة اليومي';
  const pageSub = isCourse ? 'سجّل حضور طلاب الدورة وملاحظاتك عليهم، وتُحفظ في سجل الحضور' : 'سجّل حفظ كل طالب ومراجعته في خطوات قليلة، وتُحفظ الأعمال في ملفه مباشرة';
  const dateLabel = new Date(day.date).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  const teacherName = me.profile.full_name;

  return (
    <div className="space-y-5">
      {/* قالب Figma: بنر أخضر لرأس الصفحة مع بطاقة المعلم (يظهر في ذلك القالب فقط) */}
      <section className="ui-only-figma relative overflow-hidden rounded-[20px] bg-navy-gradient p-6 text-white shadow-lift sm:p-8">
        <div className="relative flex flex-col gap-5 lg:flex-row lg:items-center lg:justify-between">
          <div className="min-w-0">
            <span className="text-xs font-bold text-white/80">متابعة الحلقة اليومية</span>
            <h1 className="mt-1 text-3xl font-extrabold sm:text-4xl">{pageTitle}</h1>
            <p className="mt-2 text-sm text-white/80">{pageSub}</p>
            <div className="mt-4 flex flex-wrap items-center gap-3">
              <DayPicker date={day.date} min={day.min_date} max={day.today} circle={active?.id} />
              <span className="text-xs font-bold text-white/80">{dateLabel}</span>
              {board && !board.closed ? <Badge tone="green">جلسة مباشرة</Badge> : null}
            </div>
          </div>
          <div className="flex shrink-0 items-center gap-3 rounded-2xl border border-white/20 bg-white/10 p-4">
            <span className="flex h-12 w-12 items-center justify-center rounded-2xl bg-white/90 text-lg font-extrabold text-primary-container" aria-hidden="true">
              {teacherName.trim().charAt(0)}
            </span>
            <div className="leading-tight">
              <div className="text-[11px] text-white/70">المعلم</div>
              <div className="text-base font-extrabold">{teacherName}</div>
              {active ? <div className="text-xs text-white/80">{active.name}</div> : null}
            </div>
          </div>
        </div>
      </section>
      <section className="ui-classic-only flex flex-col gap-4 rounded-2xl border border-line bg-white p-5 shadow-card lg:flex-row lg:items-center lg:justify-between">
        <div className="flex items-start gap-3">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-xl bg-primary-container text-gold-300">{Icon.book('h-6 w-6')}</span>
          <div>
            <div className="flex flex-wrap items-center gap-2">
              <h1 className="text-2xl font-extrabold text-primary-container">{pageTitle}</h1>
              {board && !board.closed ? <Badge tone="green">جلسة مباشرة</Badge> : null}
            </div>
            <p className="mt-1 text-sm text-ink-muted">{pageSub}</p>
            <div className="mt-2 flex flex-wrap gap-2 text-xs font-bold text-primary-container">
              <span className="inline-flex items-center gap-1.5 rounded-lg bg-navy-50 px-3 py-1.5">{Icon.user('h-4 w-4 text-gold-600')} {teacherName}</span>
              {active ? <span className="inline-flex items-center gap-1.5 rounded-lg bg-navy-50 px-3 py-1.5">{Icon.students('h-4 w-4 text-gold-600')} {active.name}</span> : null}
            </div>
          </div>
        </div>
        <div className="flex flex-col items-start gap-2">
          <DayPicker date={day.date} min={day.min_date} max={day.today} circle={active?.id} />
          <span className="inline-flex items-center gap-1.5 text-xs font-bold text-ink-muted">{Icon.clock('h-4 w-4 text-gold-600')} {dateLabel}</span>
        </div>
      </section>

      {day.circles.length > 1 ? (
        <nav className="flex gap-1 overflow-x-auto rounded-xl bg-white p-1.5 shadow-card" aria-label="حلقاتي">
          {day.circles.map((c) => (
            <Link key={c.id} href={`/today?circle=${c.id}&date=${day.date}`} aria-current={c.id === active?.id ? 'page' : undefined} className={`whitespace-nowrap rounded-lg px-4 py-2 text-sm font-bold ${c.id === active?.id ? 'bg-primary-container text-white' : 'text-ink-muted hover:bg-navy-50'}`}>
              {c.name}
            </Link>
          ))}
        </nav>
      ) : null}

      {!day.circles.length ? (
        <Card>
          <Notice>ليس لك حلقة منعقدة مجدولة في هذا اليوم، فلا يلزم إقرار حضور. اختر يوماً آخر من الأعلى إن لزم.</Notice>
          {day.cancelled_circles.map((c) => (
            <p key={c.id} className="mt-3 text-sm text-ink-muted">
              <Badge tone="gray">لم تنعقد</Badge> {c.name}: {c.reason}. هذا لا يُعدّ غياباً منك.
            </p>
          ))}
        </Card>
      ) : !day.work_enabled ? (
        <Card title="الخطوة الأولى: إقرار الحضور">
          <div className="space-y-3">
            <p className="text-sm text-ink-muted">لا تظهر لك أسماء الطلاب ولا يُسجَّل لهم تقدم قبل إقرارك بحضورك في هذا اليوم ({dateLabel}). يمكنك تغيير اليوم من الأعلى لتسجيل يوم سابق. يُسجَّل مرة واحدة في اليوم مهما تعددت حلقاتك.</p>
            <AttendanceButton date={day.date} label="أُقرّ بحضوري في هذا اليوم" />
          </div>
        </Card>
      ) : board ? (
        <>
          {board.closed ? <Notice>اليوم أُغلق إدارياً: التسجيل والتعديل فيه للإدارة فقط.</Notice> : null}
          {!board.scheduled || board.cancelled ? <Notice>لا تُسجَّل أعمال: الحلقة {board.cancelled ? 'لم تنعقد' : 'غير مجدولة'} في هذا اليوم.</Notice> : null}
          <TeacherBoard key={active!.id} circleType={active!.type} circleId={active!.id} date={board.date} disabled={board.closed || !board.scheduled || board.cancelled} students={board.students} history={history} />
          <p className={`text-center text-xs text-ink-muted ${isCourse ? 'hidden' : ''}`}>
            للتعديل أو إلغاء عمل مسجَّل، أو تأكيد إتمام جزء:{' '}
            <Link href={`/circles/${active!.id}/day`} className="font-bold text-primary-container hover:underline">
              شاشة الحلقة التفصيلية
            </Link>
          </p>
        </>
      ) : null}
    </div>
  );
}
