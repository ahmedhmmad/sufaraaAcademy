import { CircleFilter } from './CircleFilter';
import { TableExport } from '@/components/TableExport';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader } from '@/components/ui';
import { can, isAttendanceManager, sectionTypeOf, studentsView } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { Cell, daysOfMonth, Kpi, Legend, MonthBar, monthOf, pct, pctLabel, rateTone, weekdayOf } from '../attendance/parts';
import { EnrollmentStateBadge } from '@/components/EnrollmentState';

interface Register {
  circle: { id: string; name: string; type: string; center_id: string };
  from: string;
  to: string;
  days: { date: string; scheduled: boolean; cancelled: boolean }[];
  students: { student_id: string; name: string; cells: Record<string, string> }[];
}

export default async function StudentAttendancePage({ searchParams }: { searchParams: Promise<{ center?: string; circle?: string; type?: string; m?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  // المعلم يرى حلقاته عبر RLS (صلاحيته نطاق حلقة فلا تظهر في قائمة الصلاحيات المركزية)؛ الإدارة تحتاج attendance.read
  if (!isAttendanceManager(me) ? !isTeacher : !can(me, 'attendance.read')) notFound();
  if (studentsView(me) !== 'full') notFound(); // D159

  const locked = sectionTypeOf(me);
  const type = locked ?? (sp.type === 'hifz' || sp.type === 'course' ? sp.type : null);
  const month = monthOf(sp.m);
  const [{ data: centers }, { data: circles }] = await checkedAll([
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('circles').select('id, name, type, center_id').eq('active', true).order('name'),
  ]);
  const centerId = sp.center && UUID_RE.test(sp.center) && (centers ?? []).some((c) => c.id === sp.center) ? sp.center : null;
  const choices = (circles ?? []).filter((c) => (!centerId || c.center_id === centerId) && (!type || c.type === type));
  const circle = (sp.circle && UUID_RE.test(sp.circle) ? choices.find((c) => c.id === sp.circle) : undefined) ?? choices[0];

  let reg: Register | null = null;
  if (circle) {
    const { data, error } = await supabase.rpc('student_attendance_register', { p_circle: circle.id, p_month: month.first });
    if (error) throw new Error(error.message);
    reg = data as Register;
  }
  // D243: حالة التسجيل الحالية؛ النسبة العامة على المسجّلين فقط
  const { data: states } = circle
    ? await supabase.from('enrollments').select('student_id, attendance_state, pause_reason, expected_return, state_since').eq('circle_id', circle.id).eq('status', 'active')
    : { data: [] };
  const stateOf = new Map((states ?? []).map((e) => [e.student_id as string, e]));
  const isRegular = (id: string) => (stateOf.get(id)?.attendance_state ?? 'regular') === 'regular';

  const days = reg ? reg.days : [];
  const rows = (reg?.students ?? []).map((s) => {
    const vals = days.map((d) => s.cells[d.date]);
    const c = (st: string) => vals.filter((v) => v === st).length;
    const present = c('present') + c('late');
    const total = present + c('absent') + c('excused');
    return { ...s, present: c('present'), late: c('late'), absent: c('absent'), excused: c('excused'), total, rate: pct(present, total) };
  });
  const sum = (k: 'present' | 'late' | 'absent' | 'excused') => rows.reduce((n, r) => n + r[k], 0);
  const counted = rows.filter((r) => isRegular(r.student_id));
  const overall = pct(counted.reduce((n, r) => n + r.present + r.late, 0), counted.reduce((n, r) => n + r.total, 0));
  const pausedN = rows.filter((r) => stateOf.get(r.student_id)?.attendance_state === 'paused').length;
  const lapsedN = rows.filter((r) => stateOf.get(r.student_id)?.attendance_state === 'lapsed').length;
  const keep = { ...(centerId ? { center: centerId } : {}), ...(circle ? { circle: circle.id } : {}), ...(type && !locked ? { type } : {}) };
  const manager = isAttendanceManager(me);

  return (
    <>
      <PageHeader
        title={manager ? 'كشف حضور الطلاب' : 'حضور طلابي'}
        subtitle="كشف شهري لكل حلقة أو دورة: صفوف الطلاب وأعمدة الأيام المجدولة، مبني من رصد المعلم"
      />
      <Card>
        <CircleFilter
          month={month.key}
          centers={centers ?? []}
          circles={((circles ?? []) as { id: string; name: string; type: string; center_id: string }[]).filter((c) => !locked || c.type === locked)}
          center={centerId ?? ''}
          type={type ?? ''}
          circle={circle?.id ?? ''}
          showCenter={manager}
          showType={manager && !locked}
        />
      </Card>

      {circle && reg ? (
        <div className="mt-5 space-y-5">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <MonthBar month={month} base="/student-attendance" keep={keep} />
            <div className="flex flex-wrap items-center gap-3">
              <Link href={`/circles/${circle.id}`} className="text-sm font-bold text-primary-container hover:underline">
                {circle.name}
              </Link>
              <TableExport report="student-attendance" params={{ circle: circle.id, m: month.key }} />
            </div>
          </div>
          <div className="grid grid-cols-2 gap-4 lg:grid-cols-4">
            <Kpi label="الطلاب" value={rows.length} />
            <Kpi label="نسبة الحضور" value={overall === null ? '—' : `${overall}%`} tone={overall === null ? 'text-ink-muted' : overall >= 90 ? 'text-ok-fg' : overall >= 75 ? 'text-warn-fg' : 'text-bad-fg'} hint={pausedN || lapsedN ? `على المسجّلين · متوقفون ${pausedN} · منقطعون ${lapsedN}` : 'الحاضرون من المرصود'} />
            <Kpi label="الغياب" value={sum('absent')} tone="text-bad-fg" />
            <Kpi label="أيام الحلقة في الشهر" value={days.filter((d) => !d.cancelled).length} hint={days.some((d) => d.cancelled) ? `${days.filter((d) => d.cancelled).length} لم تنعقد` : undefined} />
          </div>

          <Card title={`كشف ${month.label}`} action={<Legend items={['present', 'absent']} />}>
            {rows.length && days.length ? (
              <div className="overflow-x-auto">
                <table className="w-full min-w-max border-separate border-spacing-0 text-sm">
                  <thead>
                    <tr className="text-xs text-ink-muted">
                      <th className="sticky start-0 z-10 bg-white px-3 py-2 text-start">الطالب</th>
                      {days.map((d) => (
                        <th key={d.date} className={`px-1 py-2 text-center font-bold ${d.cancelled ? 'text-bad-fg' : ''}`} title={d.cancelled ? 'لم تنعقد' : d.date}>
                          <div className="tabular-nums">{Number(d.date.slice(8))}</div>
                          <div className="text-[10px] font-normal">{weekdayOf(d.date)}</div>
                        </th>
                      ))}
                      <th className="px-3 py-2 text-center">حاضر</th>
                      <th className="px-3 py-2 text-center">غائب</th>
                      <th className="px-3 py-2 text-center">النسبة</th>
                    </tr>
                  </thead>
                  <tbody>
                    {rows.map((r) => (
                      <tr key={r.student_id} className="hover:bg-navy-50/50">
                        <td className="sticky start-0 z-10 whitespace-nowrap border-t border-line-soft bg-white px-3 py-1.5">
                          <Link href={`/students/${r.student_id}`} className="font-bold text-primary-container hover:underline">
                            {r.name}
                          </Link>
                          {stateOf.get(r.student_id) ? <> <EnrollmentStateBadge s={stateOf.get(r.student_id)!} /></> : null}
                        </td>
                        {days.map((d) => (
                          <td key={d.date} className={`border-t border-line-soft px-1 py-1.5 text-center ${d.cancelled ? 'bg-bad-bg/30' : ''}`}>
                            <Cell status={r.cells[d.date]} />
                          </td>
                        ))}
                        <td className="border-t border-line-soft px-3 py-1.5 text-center tabular-nums text-ok-fg">{r.present + r.late}</td>
                        <td className={`border-t border-line-soft px-3 py-1.5 text-center tabular-nums ${r.absent ? 'font-bold text-bad-fg' : ''}`}>{r.absent}</td>
                        <td className="border-t border-line-soft px-3 py-1.5 text-center">
                          <Badge tone={rateTone(r.rate)}>{pctLabel(r.present + r.late, r.total)}</Badge>
                        </td>
                      </tr>
                    ))}
                    <tr className="text-xs font-bold text-ink-muted">
                      <td className="sticky start-0 z-10 border-t-2 border-line bg-white px-3 py-2">الحاضرون</td>
                      {days.map((d) => (
                        <td key={d.date} className="border-t-2 border-line px-1 py-2 text-center tabular-nums">
                          {rows.filter((r) => r.cells[d.date] === 'present' || r.cells[d.date] === 'late').length}
                        </td>
                      ))}
                      <td colSpan={3} className="border-t-2 border-line" />
                    </tr>
                  </tbody>
                </table>
              </div>
            ) : (
              <Empty>{rows.length ? 'لا أيام مجدولة أو مرصودة في هذا الشهر.' : 'لا طلاب مسجَّلون في هذه الحلقة في الشهر.'}</Empty>
            )}
          </Card>
        </div>
      ) : (
        <div className="mt-5">
          <Empty>لا حلقات في هذا النطاق.</Empty>
        </div>
      )}
    </>
  );
}
