import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader } from '@/components/ui';
import { TableExport } from '@/components/TableExport';
import { requireSession } from '@/lib/server/session';
import { loadTeacherRegister } from '@/lib/server/teacher-attendance';
import { Cell, Kpi, Legend, MonthBar, pct, pctLabel, rateTone, weekdayOf } from './parts';

export default async function TeacherAttendancePage({ searchParams }: { searchParams: Promise<{ center?: string; type?: string; m?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const reg = await loadTeacherRegister(supabase, me, sp);
  if (!reg) notFound();
  const { manager, month, days, locked, type, centerId, centers, rows, overall } = reg;
  const keep = { ...(centerId ? { center: centerId } : {}), ...(type && !locked ? { type } : {}) };

  return (
    <>
      <PageHeader
        title={manager ? 'كشف حضور المعلمين' : 'سجل حضوري'}
        subtitle="كشف شهري مبني من إقرار كل معلم بحضوره. الغياب يُشتق من يوم مجدول بلا إقرار يعقبه إقرار في يوم لاحق"
      />
      {manager ? (
        <Card>
          <form method="get" className="flex flex-wrap items-end gap-2">
            <input type="hidden" name="m" value={month.key} />
            <label className="text-sm">
              <span className="mb-1 block text-ink-muted">المركز</span>
              <select name="center" defaultValue={centerId ?? ''} className={`${inputCls} min-w-44`}>
                <option value="">كل المراكز</option>
                {centers.map((c) => (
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
                <span className="mb-1 block text-ink-muted">القسم</span>
                <select name="type" defaultValue={type ?? ''} className={`${inputCls} min-w-36`}>
                  <option value="">الكل</option>
                  <option value="hifz">التحفيظ</option>
                  <option value="course">الدورات</option>
                </select>
              </label>
            )}
            <button type="submit" className={btnGhost}>
              عرض
            </button>
          </form>
        </Card>
      ) : null}

      <div className="mt-5 space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <MonthBar month={month} base="/attendance" keep={keep} />
          <TableExport report="teacher-attendance" params={{ ...keep, m: month.key }} />
        </div>
        <div className="grid grid-cols-2 gap-4 lg:grid-cols-4">
          <Kpi label={manager ? 'المعلمون' : 'أيام العمل'} value={manager ? rows.length : (rows[0]?.due ?? 0)} />
          <Kpi label="نسبة الحضور" value={overall === null ? '—' : `${overall}%`} tone={overall === null ? 'text-ink-muted' : overall >= 90 ? 'text-ok-fg' : overall >= 75 ? 'text-warn-fg' : 'text-bad-fg'} hint="حاضر أو معذور من الأيام المحسومة" />
          <Kpi label="أيام الغياب" value={rows.reduce((n, r) => n + r.absent, 0)} tone="text-bad-fg" />
          <Kpi label="بلا إقرار لم تُحسم" value={rows.reduce((n, r) => n + r.unrecorded, 0)} tone="text-warn-fg" />
        </div>

        <Card title={`كشف ${month.label}`} action={<Legend items={['present', 'absent', 'excused', 'unrecorded']} />}>
          {rows.length && days.length ? (
            <div className="overflow-x-auto">
              <table className="w-full min-w-max border-separate border-spacing-0 text-sm">
                <thead>
                  <tr className="text-xs text-ink-muted">
                    <th className="sticky start-0 z-10 bg-white px-3 py-2 text-start">المعلم</th>
                    {days.map((d) => (
                      <th key={d} className="px-1 py-2 text-center font-bold" title={d}>
                        <div className="tabular-nums">{Number(d.slice(8))}</div>
                        <div className="text-[10px] font-normal">{weekdayOf(d)}</div>
                      </th>
                    ))}
                    <th className="px-3 py-2 text-center">حاضر</th>
                    <th className="px-3 py-2 text-center">غائب</th>
                    <th className="px-3 py-2 text-center">النسبة</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((r) => (
                    <tr key={r.user_id} className="hover:bg-navy-50/50">
                      <td className="sticky start-0 z-10 whitespace-nowrap border-t border-line-soft bg-white px-3 py-1.5">
                        {manager ? (
                          <Link href={`/staff/${r.user_id}?m=${month.key}`} className="font-bold text-primary-container hover:underline">
                            {r.name}
                          </Link>
                        ) : (
                          <span className="font-bold text-primary-container">{r.name}</span>
                        )}
                        {r.center_name ? <div className="text-xs text-ink-muted">{r.center_name}</div> : null}
                      </td>
                      {days.map((d) => (
                        <td key={d} className="border-t border-line-soft px-1 py-1.5 text-center">
                          {!r.cells[d] || r.cells[d] === 'not_due' ? <span className="text-line">–</span> : <Cell status={r.cells[d]} />}
                        </td>
                      ))}
                      <td className="border-t border-line-soft px-3 py-1.5 text-center tabular-nums text-ok-fg">{r.present}</td>
                      <td className={`border-t border-line-soft px-3 py-1.5 text-center tabular-nums ${r.absent ? 'font-bold text-bad-fg' : ''}`}>{r.absent}</td>
                      <td className="border-t border-line-soft px-3 py-1.5 text-center">
                        <Badge tone={rateTone(pct(r.present, r.decided))}>{pctLabel(r.present, r.decided)}</Badge>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : (
            <Empty>{rows.length ? 'لا أيام في هذا الشهر بعد.' : 'لا معلمين في هذا النطاق.'}</Empty>
          )}
        </Card>
      </div>
    </>
  );
}
