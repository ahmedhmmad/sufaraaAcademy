import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { can, isAttendanceManager, sectionTypeOf } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { Kpi, pct, pctLabel, rangeOf, rateTone } from '../attendance/parts';

interface StudentRow {
  student_id: string;
  circle_id: string;
  name: string;
  circle_name: string;
  center_name: string;
  present: number;
  late: number;
  absent: number;
  excused: number;
  last_absent: string | null;
}
interface DayAgg {
  date: string;
  present: number;
  late: number;
  absent: number;
  excused: number;
}

export default async function StudentAttendancePage({
  searchParams,
}: {
  searchParams: Promise<{ center?: string; circle?: string; type?: string; from?: string; to?: string; only?: string }>;
}) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  if (!(isAttendanceManager(me) || isTeacher) || !can(me, 'attendance.read')) notFound();

  const locked = sectionTypeOf(me);
  const type = locked ?? (sp.type === 'hifz' || sp.type === 'course' ? sp.type : null);
  const { from, to } = rangeOf(sp);
  const [{ data: centers }, { data: circles }] = await checkedAll([
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('circles').select('id, name, type, center_id').order('name'),
  ]);
  const centerId = sp.center && UUID_RE.test(sp.center) && (centers ?? []).some((c) => c.id === sp.center) ? sp.center : null;
  const visibleCircles = (circles ?? []).filter((c) => (!centerId || c.center_id === centerId) && (!type || c.type === type));
  const circleId = sp.circle && UUID_RE.test(sp.circle) && visibleCircles.some((c) => c.id === sp.circle) ? sp.circle : null;
  const onlyAbsent = sp.only === 'absent';

  const { data, error } = await supabase.rpc('student_attendance_report', { p_center: centerId, p_circle: circleId, p_type: type, p_from: from, p_to: to });
  if (error) throw new Error(error.message);
  const report = data as { students: StudentRow[]; days: DayAgg[] };

  const all = report.students.map((s) => {
    const total = s.present + s.late + s.absent + s.excused;
    return { ...s, total, rate: pct(s.present + s.late, total) };
  });
  const rows = onlyAbsent ? all.filter((s) => s.absent > 0) : all;
  const t = all.reduce((a, s) => ({ present: a.present + s.present, late: a.late + s.late, absent: a.absent + s.absent, excused: a.excused + s.excused }), { present: 0, late: 0, absent: 0, excused: 0 });
  const total = t.present + t.late + t.absent + t.excused;
  const overall = pct(t.present + t.late, total);
  const peak = Math.max(1, ...report.days.map((d) => d.present + d.late + d.absent + d.excused));
  const link = (extra: Record<string, string>) => {
    const p = new URLSearchParams({ from, to, ...(centerId ? { center: centerId } : {}), ...(circleId ? { circle: circleId } : {}), ...(type && !locked ? { type } : {}), ...extra });
    return `/student-attendance?${p.toString()}`;
  };

  return (
    <>
      <PageHeader title={isAttendanceManager(me) ? 'سجل حضور الطلاب' : 'حضور طلابي'} subtitle="يُبنى من رصد المعلم لحالة كل طالب في حلقته (حاضر، متأخر، غائب، معذور)" />
      <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
        <Kpi label="الطلاب" value={all.length} />
        <Kpi label="نسبة الحضور" value={overall === null ? '—' : `${overall}%`} tone={overall === null ? 'text-ink-muted' : overall >= 90 ? 'text-ok-fg' : overall >= 75 ? 'text-warn-fg' : 'text-bad-fg'} hint="حاضر ومتأخر من كل المرصود" />
        <Kpi label="غياب" value={t.absent} tone="text-bad-fg" />
        <Kpi label="معذورون" value={t.excused} tone="text-warn-fg" />
      </div>

      <Card>
        <form method="get" className="flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">المركز</span>
            <select name="center" defaultValue={centerId ?? ''} className={`${inputCls} min-w-40`}>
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
              <select name="type" defaultValue={type ?? ''} className={`${inputCls} min-w-32`}>
                <option value="">الكل</option>
                <option value="hifz">التحفيظ</option>
                <option value="course">الدورات</option>
              </select>
            </label>
          )}
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">الحلقة</span>
            <select name="circle" defaultValue={circleId ?? ''} className={`${inputCls} min-w-40`}>
              <option value="">كل الحلقات</option>
              {visibleCircles.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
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

      <div className="mt-5 grid gap-5 xl:grid-cols-3">
        <div className="xl:col-span-2">
          <Card
            title="الطلاب"
            action={
              <nav className="flex gap-1 rounded-lg bg-navy-50 p-1 text-xs font-bold">
                <Link href={link({})} className={`rounded-md px-3 py-1 ${!onlyAbsent ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
                  الكل ({all.length})
                </Link>
                <Link href={link({ only: 'absent' })} className={`rounded-md px-3 py-1 ${onlyAbsent ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
                  من غاب ({all.filter((s) => s.absent > 0).length})
                </Link>
              </nav>
            }
          >
            {rows.length ? (
              <Table head={['الطالب', 'الحلقة', 'حاضر', 'متأخر', 'غائب', 'معذور', 'آخر غياب', 'النسبة']}>
                {rows.map((s) => (
                  <tr key={`${s.student_id}-${s.circle_id}`}>
                    <td className={td}>
                      <Link href={`/students/${s.student_id}`} className="font-bold text-primary-container hover:underline">
                        {s.name}
                      </Link>
                      <div className="text-xs text-ink-muted">{s.center_name}</div>
                    </td>
                    <td className={`${td} text-sm`}>{s.circle_name}</td>
                    <td className={`${td} tabular-nums text-ok-fg`}>{s.present}</td>
                    <td className={`${td} tabular-nums`}>{s.late}</td>
                    <td className={`${td} tabular-nums ${s.absent ? 'font-bold text-bad-fg' : ''}`}>{s.absent}</td>
                    <td className={`${td} tabular-nums`}>{s.excused}</td>
                    <td className={`${td} text-xs tabular-nums text-ink-muted`}>{s.last_absent ?? '—'}</td>
                    <td className={td}>
                      <Badge tone={rateTone(s.rate)}>{pctLabel(s.present + s.late, s.total)}</Badge>
                    </td>
                  </tr>
                ))}
              </Table>
            ) : (
              <Empty>{onlyAbsent ? 'لا غياب في هذه الفترة.' : 'لا طلاب في هذا النطاق.'}</Empty>
            )}
          </Card>
        </div>

        <Card title="حسب اليوم">
          {report.days.length ? (
            <ul className="space-y-2">
              {report.days
                .slice()
                .reverse()
                .map((d) => {
                  const n = d.present + d.late + d.absent + d.excused;
                  const w = (v: number) => `${(v / peak) * 100}%`;
                  return (
                    <li key={d.date}>
                      <div className="mb-1 flex items-center justify-between text-xs">
                        <span className="tabular-nums text-ink-muted">{d.date}</span>
                        <span className="tabular-nums">
                          <b className="text-ok-fg">{d.present + d.late}</b>
                          {d.absent ? <b className="ms-2 text-bad-fg">غ {d.absent}</b> : null}
                          {d.excused ? <b className="ms-2 text-warn-fg">ع {d.excused}</b> : null}
                          <span className="ms-2 text-ink-muted">من {n}</span>
                        </span>
                      </div>
                      <div className="flex h-2 overflow-hidden rounded-full bg-navy-50" role="img" aria-label={`حاضر ${d.present + d.late} غائب ${d.absent} معذور ${d.excused}`}>
                        <span className="bg-ok-fg" style={{ width: w(d.present + d.late) }} />
                        <span className="bg-warn-fg" style={{ width: w(d.excused) }} />
                        <span className="bg-bad-fg" style={{ width: w(d.absent) }} />
                      </div>
                    </li>
                  );
                })}
            </ul>
          ) : (
            <Empty>لا حضور مرصود في الفترة.</Empty>
          )}
        </Card>
      </div>
    </>
  );
}
