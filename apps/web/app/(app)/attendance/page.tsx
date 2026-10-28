import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { can, isAttendanceManager, sectionTypeOf } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { CorrectAttendance } from './CorrectAttendance';
import { Kpi, pct, pctLabel, rangeOf, rateTone } from './parts';

interface TeacherRow {
  user_id: string;
  name: string;
  center_id: string;
  center_name: string;
  circles: string[];
  due: number;
  present: number;
  excused: number;
  absent: number;
  unrecorded: number;
  pending: number;
}
interface DayRow {
  date: string;
  due: boolean;
  status: 'present' | 'absent' | 'excused' | 'not_due' | 'pending' | 'unrecorded';
  source: string | null;
  derived_absence: boolean;
}

const STATUS_AR: Record<DayRow['status'], { label: string; tone: 'green' | 'red' | 'gold' | 'gray' | 'navy' }> = {
  present: { label: 'حاضر', tone: 'green' },
  absent: { label: 'غائب', tone: 'red' },
  excused: { label: 'معذور (تصحيح إداري)', tone: 'gold' },
  not_due: { label: 'ليس يوم عمل', tone: 'gray' },
  pending: { label: 'لم يُسجَّل بعد', tone: 'navy' },
  unrecorded: { label: 'بلا تسجيل (لم يُحسم)', tone: 'gold' },
};

export default async function TeacherAttendancePage({
  searchParams,
}: {
  searchParams: Promise<{ center?: string; type?: string; teacher?: string; from?: string; to?: string }>;
}) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  if (!isAttendanceManager(me)) {
    if (!isTeacher) notFound();
    // المعلم يرى سجل حضوره هو فقط
    const { from, to } = rangeOf(sp);
    const res = await supabase.rpc('list_teacher_attendance', { p_user: me.profile.id, p_from: from, p_to: to });
    if (res.error) throw new Error(res.error.message);
    const mine = (res.data as DayRow[]).slice().reverse();
    const n = (st: DayRow['status']) => mine.filter((d) => d.status === st).length;
    const decided = n('present') + n('excused') + n('absent') + n('unrecorded');
    return (
      <>
        <PageHeader title="سجل حضوري" subtitle="يُبنى من إقرارك بحضورك في أيام عملك. يوم مجدول بلا إقرار يعقبه إقرار في يوم لاحق يُحسب غياباً" />
        <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
          <Kpi label="أيام العمل" value={mine.filter((d) => d.due).length} />
          <Kpi label="حاضر" value={n('present') + n('excused')} tone="text-ok-fg" />
          <Kpi label="غائب" value={n('absent')} tone="text-bad-fg" />
          <Kpi label="نسبة الحضور" value={pctLabel(n('present') + n('excused'), decided)} />
        </div>
        <Card>
          <form method="get" className="flex flex-wrap items-end gap-2">
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">من</span>
              <input name="from" type="date" defaultValue={from} className={inputCls} />
            </label>
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">إلى</span>
              <input name="to" type="date" defaultValue={to} className={inputCls} />
            </label>
            <button type="submit" className={btnGhost}>
              عرض
            </button>
          </form>
        </Card>
        <div className="mt-5">
          <Card title="الأيام">
            {mine.length ? (
              <Table head={['التاريخ', 'الحالة']}>
                {mine.filter((d) => d.status !== 'not_due').map((r) => {
                  const st = STATUS_AR[r.status];
                  return (
                    <tr key={r.date}>
                      <td className={`${td} tabular-nums`}>{r.date}</td>
                      <td className={td}>
                        <Badge tone={st.tone}>{st.label}</Badge>
                      </td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا أيام في الفترة.</Empty>
            )}
          </Card>
        </div>
      </>
    );
  }
  if (!can(me, 'teacher_attendance.read')) notFound();

  const locked = sectionTypeOf(me);
  const type = locked ?? (sp.type === 'hifz' || sp.type === 'course' ? sp.type : null);
  const { from, to } = rangeOf(sp);
  const { data: centers } = await supabase.from('centers').select('id, name').order('name').throwOnError();
  const centerId = sp.center && UUID_RE.test(sp.center) && (centers ?? []).some((c) => c.id === sp.center) ? sp.center : null;

  const { data, error } = await supabase.rpc('teacher_attendance_report', { p_center: centerId, p_type: type, p_from: from, p_to: to });
  if (error) throw new Error(error.message);
  const rows = (data as TeacherRow[]).map((r) => {
    const decided = r.present + r.excused + r.absent + r.unrecorded;
    return { ...r, decided, rate: pct(r.present + r.excused, decided) };
  });

  const sum = (k: 'present' | 'absent' | 'unrecorded' | 'excused') => rows.reduce((n, r) => n + r[k], 0);
  const decided = rows.reduce((n, r) => n + r.decided, 0);
  const overall = pct(sum('present') + sum('excused'), decided);

  const teacher = sp.teacher && UUID_RE.test(sp.teacher) ? rows.find((r) => r.user_id === sp.teacher) : undefined;
  let days: DayRow[] = [];
  if (teacher) {
    const res = await supabase.rpc('list_teacher_attendance', { p_user: teacher.user_id, p_from: from, p_to: to });
    if (res.error) throw new Error(res.error.message);
    days = (res.data as DayRow[]).slice().reverse();
  }
  const canCorrect = teacher ? can(me, 'teacher_attendance.correct', teacher.center_id) : false;
  const qs = (extra: Record<string, string>) => {
    const p = new URLSearchParams({ from, to, ...(centerId ? { center: centerId } : {}), ...(type && !locked ? { type } : {}), ...extra });
    return `/attendance?${p.toString()}`;
  };

  return (
    <>
      <PageHeader title="سجل حضور المعلمين" subtitle="يُبنى من إقرار كل معلم بحضوره. الغياب يُشتق من يوم مجدول بلا إقرار يعقبه إقرار في يوم لاحق" />
      <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
        <Kpi label="المعلمون" value={rows.length} />
        <Kpi label="نسبة الحضور" value={overall === null ? '—' : `${overall}%`} tone={overall === null ? 'text-ink-muted' : overall >= 90 ? 'text-ok-fg' : overall >= 75 ? 'text-warn-fg' : 'text-bad-fg'} hint="أيام حاضر أو معذور من الأيام المحسومة" />
        <Kpi label="أيام الغياب" value={sum('absent')} tone="text-bad-fg" />
        <Kpi label="أيام بلا إقرار لم تُحسم" value={sum('unrecorded')} tone="text-warn-fg" />
      </div>

      <Card>
        <form method="get" className="flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">المركز</span>
            <select name="center" defaultValue={centerId ?? ''} className={`${inputCls} min-w-44`}>
              <option value="">كل المراكز</option>
              {(centers ?? []).map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
          {locked ? (
            <span className="pb-2 text-sm font-bold text-primary-container">{locked === 'hifz' ? 'حلقات التحفيظ' : 'حلقات الدورات'}</span>
          ) : (
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">القسم</span>
              <select name="type" defaultValue={type ?? ''} className={`${inputCls} min-w-36`}>
                <option value="">الكل</option>
                <option value="hifz">التحفيظ</option>
                <option value="course">الدورات</option>
              </select>
            </label>
          )}
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">من</span>
            <input name="from" type="date" defaultValue={from} className={inputCls} />
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">إلى</span>
            <input name="to" type="date" defaultValue={to} className={inputCls} />
          </label>
          <button type="submit" className={btnGhost}>
            عرض
          </button>
        </form>
      </Card>

      <div className="mt-5 space-y-5">
        <Card title="المعلمون في الفترة" action={<span className="text-xs text-ink-muted">{from} ← {to}</span>}>
          {rows.length ? (
            <Table head={['المعلم', 'المركز', 'حلقاته', 'أيام العمل', 'حاضر', 'غائب', 'لم يُحسم', 'النسبة', '']}>
              {rows.map((r) => (
                <tr key={r.user_id} className={r.user_id === teacher?.user_id ? 'bg-navy-50/60' : ''}>
                  <td className={`${td} font-bold text-primary-container`}>{r.name}</td>
                  <td className={td}>{r.center_name}</td>
                  <td className={`${td} text-xs text-ink-muted`}>{r.circles.join('، ') || '—'}</td>
                  <td className={`${td} tabular-nums`}>{r.due}</td>
                  <td className={`${td} tabular-nums text-ok-fg`}>{r.present + r.excused}</td>
                  <td className={`${td} tabular-nums ${r.absent ? 'font-bold text-bad-fg' : ''}`}>{r.absent}</td>
                  <td className={`${td} tabular-nums ${r.unrecorded ? 'text-warn-fg' : ''}`}>{r.unrecorded}</td>
                  <td className={td}>
                    <Badge tone={rateTone(r.rate)}>{pctLabel(r.present + r.excused, r.decided)}</Badge>
                  </td>
                  <td className={td}>
                    <Link href={qs({ teacher: r.user_id })} className="text-sm font-bold text-primary-container hover:underline">
                      الأيام
                    </Link>
                  </td>
                </tr>
              ))}
            </Table>
          ) : (
            <Empty>لا معلمين في هذا النطاق.</Empty>
          )}
        </Card>

        {teacher ? (
          <Card title={`أيام ${teacher.name}`} action={<Link href={qs({})} className="text-xs font-bold text-primary-container hover:underline">إغلاق</Link>}>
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
                      <td className={td}>{canCorrect && r.status !== 'not_due' ? <CorrectAttendance teacherId={teacher.user_id} centerId={teacher.center_id} date={r.date} /> : null}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا أيام في الفترة.</Empty>
            )}
          </Card>
        ) : null}
      </div>
    </>
  );
}
