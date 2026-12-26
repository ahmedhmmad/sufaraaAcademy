'use client';

import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { attendanceRate, longDay, metricLabel, rowProblem, showValue, siteMoved, type CenterRow, type KindTable, type Metric, type Values, type View } from '@/lib/reports/weekly-admin';
import { useAction } from '@/lib/use-action';

function RowEditor({ reportId, table, view, row, onClose }: { reportId: string; table: KindTable; view: View; row: CenterRow; onClose: () => void }) {
  const { kind, period } = table;
  const { metrics } = view;
  const { busy, error, ready, run } = useAction();
  const written = (n: number | null) => (n === null ? '' : String(n));
  const site = (m: Metric) => row.cells[m]?.site ?? null;
  const [text, setText] = useState(() => Object.fromEntries(metrics.map((m) => [m, written(row.values[m])])) as Record<Metric, string>);
  const [note, setNote] = useState(metrics.map((m) => row.cells[m]?.note).find(Boolean) ?? '');
  const parse = (m: Metric) => { const t = text[m].trim(); return t === '' ? (site(m) === null ? null : NaN) : /^\d{1,6}$/.test(t) ? Number(t) : NaN; };
  // ما ليس في هذا الجدول يبقى كما هو، فيُفحص التناقض مع أرقام الجدول الآخر
  const values = { ...row.values, ...Object.fromEntries(metrics.map((m) => [m, parse(m)])) } as Values;
  const problem = rowProblem(values, kind, metrics, metrics.filter((m) => site(m) === null));
  const changed = metrics.filter((m) => values[m] !== row.values[m]);
  // ما كان يراه المستخدم يُرسل معه: إن غيّره غيره رفضته القاعدة
  const send = (list: readonly Metric[], value: (m: Metric) => number | null, success: string) =>
    run(
      () => rpc('set_weekly_admin_facts', {
        p_report: reportId, p_kind: kind, p_center: row.center_id, p_note: note,
        p_values: Object.fromEntries(list.map((m) => [m, value(m)])), p_seen: Object.fromEntries(list.map((m) => [m, row.values[m]])),
      }),
      { success, onOk: onClose },
    );
  const edited = metrics.filter((m) => row.cells[m] && row.cells[m]!.edited !== null);
  return (
    <div className="space-y-3 rounded-xl bg-navy-50 p-4">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        {metrics.map((m) => (
          <label key={m} className="block text-xs font-bold text-gold-700">
            {metricLabel(m, kind, period).replace('\n', ' ')}
            <input inputMode="numeric" className={`${inputCls} mt-1 tabular-nums`} value={text[m]} onChange={(e) => setText((t) => ({ ...t, [m]: e.target.value }))} />
            <span className="mt-1 block font-normal text-ink-muted">
              {site(m) === null ? 'لا يُسجَّل في الموقع' : `في الموقع: ${site(m)}`}
              {written(site(m)) !== text[m].trim() ? (
                <button type="button" className="ms-2 font-bold text-navy underline" onClick={() => setText((t) => ({ ...t, [m]: written(site(m)) }))}>{site(m) === null ? 'تفريغ' : 'إرجاع'}</button>
              ) : null}
            </span>
          </label>
        ))}
        <label className="block text-xs font-bold text-gold-700">
          سبب التعديل (اختياري)
          <input maxLength={300} className={`${inputCls} mt-1`} value={note} onChange={(e) => setNote(e.target.value)} />
        </label>
      </div>
      {problem ? <p className="text-sm font-bold text-bad-fg">{problem}</p> : view.key === 'attendance' ? <p className="text-sm text-ink-muted">نسبة الحضور: <b className="text-navy">{attendanceRate(values)}</b> (تُحسب تلقائياً)</p> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || !!problem || !changed.length} onClick={() => send(changed, (m) => values[m], 'حُفظت القيم')}>حفظ القيم</button>
        {edited.length ? <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => send(edited, () => null, 'أُرجعت قيم الموقع')}>إرجاع كل قيم الموقع</button> : null}
        <button type="button" className={btnGhost} onClick={onClose}>إلغاء</button>
      </div>
    </div>
  );
}

/** جدول مركز لكل صف (spec/127 §3): القيمة النهائية، وتحت المعدّلة قيمة الموقع ومن عدّلها */
const th = 'whitespace-pre-line px-2 py-2.5 text-center text-xs font-bold leading-5';
const td = 'px-2 py-3 text-center align-middle';

export function FactsTable({ reportId, table, view, editable, busy, onHide }: { reportId: string; table: KindTable; view: View; editable: boolean; busy: boolean; onHide: (key: string) => void }) {
  const [open, setOpen] = useState<string | null>(null);
  const { kind, period } = table;
  const { metrics } = view;
  // جدول الأنواع أعمدته ضيقة: تفاصيل التعديل عند المرور عليه وفي نموذج التعديل
  const wide = view.key === 'types';
  const editing = table.rows.find((r) => r.center_id === open);
  const link = 'whitespace-nowrap text-xs font-bold text-gold-700 hover:underline disabled:opacity-50';
  return (
    <section className={view.hidden ? 'opacity-60' : ''}>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
        <h3 className="font-bold text-navy">{view.title} {view.hidden ? <Badge>مخفي من التقرير</Badge> : null}</h3>
        {editable ? <button type="button" className={link} disabled={busy} onClick={() => onHide(view.hideKey)}>{`${view.hidden ? 'إظهار' : 'إخفاء'} ${view.hideKey === kind && table.views.length > 1 ? 'القسم كله' : 'الجدول'}`}</button> : null}
      </div>
      <div className="overflow-x-auto rounded-xl border border-line">
        <table className="w-full min-w-[46rem] border-collapse text-sm">
          <thead className="bg-navy-50 text-primary-container">
            <tr>
              <th className="sticky start-0 z-10 min-w-36 bg-navy-50 px-3 py-2.5 text-right text-xs font-bold">المركز</th>
              {metrics.map((m) => <th key={m} className={th}>{metricLabel(m, kind, period)}</th>)}
              {view.computed.map((c) => <th key={c.label} className={th}>{c.label}</th>)}
              {editable ? <th className={th} aria-label="إجراءات" /> : null}
            </tr>
          </thead>
          <tbody className="divide-y divide-line">
        {table.rows.map((row) => (
            <tr key={row.center_id} className={row.hidden ? 'opacity-50' : ''}>
              <td className="sticky start-0 z-10 bg-white px-3 py-3 text-right font-bold text-navy">{row.center} {row.hidden ? <Badge>مخفي</Badge> : null}</td>
              {metrics.map((m) => {
                const f = row.cells[m];
                return (
                  <td key={m} className={`${td} tabular-nums`}>
                    <span className="font-bold">{showValue(row.values[m])}</span>
                    {f && f.edited !== null ? (
                      <span className="mt-1 block text-xs text-ink-muted" title={[f.site === null ? '' : `الموقع: ${f.site}`, f.by, f.at ? longDay(f.at.slice(0, 10)) : '', f.note].filter(Boolean).join('، ')}>
                        {f.site === null ? <span className="font-bold text-gold-700">إفادة</span> : <><span className="font-bold text-gold-700">معدّلة</span>{wide ? null : <>، الموقع: {f.site}</>}</>}
                        {f.by && !wide ? <span className="block">{f.by}{f.at ? `، ${longDay(f.at.slice(0, 10))}` : ''}</span> : null}
                        {siteMoved(f) ? <span className="block font-bold text-warn-fg">تغيّرت قيمة الموقع (كانت {f.site_at_edit})</span> : null}
                      </span>
                    ) : null}
                  </td>
                );
              })}
              {view.computed.map((c) => <td key={c.label} className={`${td} font-bold`}>{c.get(row.values)}</td>)}
              {editable ? (
                <td className={td}>
                  <div className="flex justify-center gap-3">
                    <button type="button" className={link} aria-expanded={open === row.center_id} onClick={() => setOpen(open === row.center_id ? null : row.center_id)}>تعديل</button>
                    <button type="button" className={link} disabled={busy} onClick={() => onHide(`${kind}:${row.center_id}`)}>{row.hidden ? 'إظهار' : 'إخفاء'}</button>
                  </div>
                </td>
              ) : null}
            </tr>
        ))}
        <tr className="bg-gold-soft font-bold text-navy">
          <td className="sticky start-0 z-10 bg-gold-soft px-3 py-3 text-right">المجموع</td>
          {metrics.map((m) => <td key={m} className={`${td} tabular-nums`}>{showValue(table.total[m])}</td>)}
          {view.computed.map((c) => <td key={c.label} className={td}>{c.get(table.total)}</td>)}
          {editable ? <td /> : null}
        </tr>
          </tbody>
        </table>
      </div>
      {editable && editing ? (
        <div className="mt-3">
          <h4 className="mb-2 text-sm font-bold text-navy">تعديل أرقام {editing.center}: {view.title}</h4>
          <RowEditor key={`${editing.center_id}:${metrics.map((m) => editing.values[m]).join()}`} reportId={reportId} table={table} view={view} row={editing} onClose={() => setOpen(null)} />
        </div>
      ) : null}
    </section>
  );
}
