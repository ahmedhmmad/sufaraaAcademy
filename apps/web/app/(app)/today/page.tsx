import Link from 'next/link';
import { notFound } from 'next/navigation';
import { EntityHero, Kpi, TabBar } from '@/components/PageKit';
import { formatQuarters } from '@/lib/quarters';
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

/** شاشة «يومي» للمعلم (إعادة هيكلة بطلب المالك، spec/32): ترويسة بالتاريخ، وخطوات اليوم، ومؤشرات الحلقة، ثم لوحة التسجيل كما هي. */
export default async function TodayPage({ searchParams }: { searchParams: Promise<{ circle?: string; date?: string }> }) {
  const { circle, date } = await searchParams;
  const { supabase, me } = await requireSession();
  if (!me.memberships.some((m) => m.role === 'teacher')) notFound();
  const { data, error } = await supabase.rpc('list_teacher_day', { p_date: date && /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : null });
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
  const dateLabel = new Date(day.date).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  const isToday = day.date === day.today;

  // أرقام اليوم للحلقة المختارة
  const students = board?.students ?? [];
  const present = students.filter((s) => s.attendance && (s.attendance.status === 'present' || s.attendance.status === 'late')).length;
  const attended = students.filter((s) => s.attendance).length;
  const worked = students.filter((s) => s.work.length).length;
  const newToday = students.reduce((n, s) => n + s.work.filter((w) => w.kind === 'new_memorization').reduce((a, w) => a + w.quarters, 0), 0);
  const follow = students.filter((s) => s.progress?.juz_completion_pending || s.open_assignments.length).length;

  // خطوات اليوم: إقرار الحضور ثم حضور الطلاب ثم الأعمال
  const steps: [string, boolean][] = [
    ['إقرار حضورك', day.work_enabled],
    [isCourse ? 'حضور الطلاب' : 'حضور الطلاب', !!students.length && attended === students.length],
    ...(isCourse ? [] : ([['أعمال الطلاب', !!students.length && worked === students.length]] as [string, boolean][])),
  ];
  const firstOpen = steps.findIndex(([, ok]) => !ok);

  return (
    <div className="space-y-5">
      <EntityHero
        back={{ href: '/', label: 'الرئيسية' }}
        title={isCourse ? 'حضور الدورة اليومي' : 'الحفظ والمراجعة اليومية'}
        meta={
          <>
            <span>المعلم: {me.profile.full_name}</span>
            <span>{dateLabel}</span>
            {!isToday ? <span className="font-bold text-gold-300">تسجيل ليوم سابق</span> : null}
          </>
        }
        actions={
          <div className="rounded-xl bg-white/10 p-2">
            <DayPicker date={day.date} min={day.min_date} max={day.today} circle={active?.id} />
          </div>
        }
      />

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
        <TabBar base="/today" tabs={day.circles.map((c) => [`${c.id}&date=${day.date}`, c.name] as const)} current={`${active?.id}&date=${day.date}`} label="حلقاتي" param="circle" />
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
        <section className="rounded-2xl border-2 border-gold bg-gold-soft p-6 text-center">
          <h2 className="text-xl font-extrabold text-navy">ابدأ بإقرار حضورك</h2>
          <p className="mx-auto mt-2 max-w-xl text-sm text-ink">تظهر أسماء الطلاب ويُسجَّل لهم بعد إقرارك بحضورك يوم {dateLabel}. يُقَرّ مرة واحدة في اليوم مهما تعددت حلقاتك.</p>
          <div className="mt-4 flex justify-center">
            <AttendanceButton date={day.date} label="أُقرّ بحضوري في هذا اليوم" />
          </div>
        </section>
      ) : board ? (
        <>
          <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
            <Kpi label="الحاضرون" value={present} unit={`من ${students.length}`} hint={attended < students.length ? `${students.length - attended} لم يُرصد حضورهم` : 'رُصد حضور الجميع'} icon="students" accent="navy" />
            {isCourse ? null : <Kpi label="سُجّلت أعمالهم" value={worked} unit={`من ${students.length}`} hint={worked < students.length ? `${students.length - worked} بلا عمل بعد` : 'اكتمل التسجيل'} icon="check" accent="green" />}
            {isCourse ? null : <Kpi label="حفظ اليوم" value={formatQuarters(newToday)} hint="مجموع الحفظ الجديد في الحلقة" icon="book" accent="gold" />}
            <Kpi label="يحتاجون متابعة" value={follow} hint="بلغوا حد الجزء أو لهم واجب مفتوح" icon="alert" accent="info" />
          </div>
          {board.closed ? <Notice>اليوم أُغلق إدارياً: التسجيل والتعديل فيه للإدارة فقط.</Notice> : null}
          {!board.scheduled || board.cancelled ? <Notice>لا تُسجَّل أعمال: الحلقة {board.cancelled ? 'لم تنعقد' : 'غير مجدولة'} في هذا اليوم.</Notice> : null}
          <TeacherBoard key={active!.id} circleType={active!.type} circleId={active!.id} date={board.date} disabled={board.closed || !board.scheduled || board.cancelled} students={board.students} history={history} />
          {isCourse ? null : (
            <p className="text-center text-xs text-ink-muted">
              لتعديل عمل مسجَّل أو إلغائه، أو تأكيد إتمام جزء:{' '}
              <Link href={`/circles/${active!.id}/day`} className="font-bold text-navy hover:underline">شاشة الحلقة التفصيلية</Link>
            </p>
          )}
        </>
      ) : null}
    </div>
  );
}
