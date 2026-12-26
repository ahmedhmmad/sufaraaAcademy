'use client';

import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { attendanceRate, KIND_TITLE, longDay, METRICS, metricLabel, rowProblem, siteMoved, type CenterRow, type Kind, type KindTable, type Metric } from '@/lib/reports/weekly-admin';
import { useAction } from '@/lib/use-action';

const flat = (m: Metric, kind: Kind) => metricLabel(m, kind).replace('\n', ' ');

function RowEditor({ reportId, kind, row, onClose }: { reportId: string; kind: Kind; row: CenterRow; onClose: () => void }) {
  const { busy, error, ready, run } = useAction();
  const [text, setText] = useState(() => Object.fromEntries(METRICS.map((m) => [m, String(row.values[m])])) as Record<Metric, string>);
  const [note, setNote] = useState(METRICS.map((m) => row.cells[m].note).find(Boolean) ?? '');
  const values = Object.fromEntries(METRICS.map((m) => [m, /^\d{1,6}$/.test(text[m].trim()) ? Number(text[m]) : NaN])) as Record<Metric, number>;
  const problem = rowProblem(values, kind);
  const changed = METRICS.filter((m) => values[m] !== row.values[m]);
  // ما كان يراه المستخدم يُرسل معه: إن غيّره غيره رفضته القاعدة
  const send = (list: readonly Metric[], value: (m: Metric) => number | null, success: string) =>
    run(
      () => rpc('set_weekly_admin_facts', {
        p_report: reportId, p_kind: kind, p_center: row.center_id, p_note: note,
        p_values: Object.fromEntries(list.map((m) => [m, value(m)])), p_seen: Object.fromEntries(list.map((m) => [m, row.values[m]])),
      }),
      { success, onOk: onClose },
    );
  const edited = METRICS.filter((m) => row.cells[m].edited !== null);
  return (
    <div className="space-y-3 rounded-xl bg-navy-50 p-4">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        {METRICS.map((m) => (
          <label key={m} className="block text-xs font-bold text-gold-700">
            {flat(m, kind)}
            <input inputMode="numeric" className={`${inputCls} mt-1 tabular-nums`} value={text[m]} onChange={(e) => setText((t) => ({ ...t, [m]: e.target.value }))} />
            <span className="mt-1 block font-normal text-ink-muted">
              في الموقع: {row.cells[m].site}
              {String(row.cells[m].site) !== text[m].trim() ? (
                <button type="button" className="ms-2 font-bold text-navy underline" onClick={() => setText((t) => ({ ...t, [m]: String(row.cells[m].site) }))}>إرجاع</button>
              ) : null}
            </span>
          </label>
        ))}
        <label className="block text-xs font-bold text-gold-700">
          سبب التعديل (اختياري)
          <input maxLength={300} className={`${inputCls} mt-1`} value={note} onChange={(e) => setNote(e.target.value)} />
        </label>
      </div>
      {problem ? <p className="text-sm font-bold text-bad-fg">{problem}</p> : <p className="text-sm text-ink-muted">نسبة الحضور: <b className="text-navy">{attendanceRate(values)}</b> (تُحسب تلقائياً)</p>}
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

export function FactsTable({ reportId, table, editable, busy, onHide }: { reportId: string; table: KindTable; editable: boolean; busy: boolean; onHide: (key: string) => void }) {
  const [open, setOpen] = useState<string | null>(null);
  const { kind } = table;
  const editing = table.rows.find((r) => r.center_id === open);
  const link = 'whitespace-nowrap text-xs font-bold text-gold-700 hover:underline disabled:opacity-50';
  return (
    <section className={table.hidden ? 'opacity-60' : ''}>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
        <h3 className="font-bold text-navy">{KIND_TITLE[kind]} {table.hidden ? <Badge>مخفي من التقرير</Badge> : null}</h3>
        {editable ? <button type="button" className={link} disabled={busy} onClick={() => onHide(kind)}>{table.hidden ? 'إظهار الجدول في التقرير' : 'إخفاء الجدول من التقرير'}</button> : null}
      </div>
      <div className="overflow-x-auto rounded-xl border border-line">
        <table className="w-full min-w-[46rem] border-collapse text-sm">
          <thead className="bg-navy-50 text-primary-container">
            <tr>
              <th className="min-w-36 px-3 py-2.5 text-right text-xs font-bold">المركز</th>
              {METRICS.map((m) => <th key={m} className={th}>{metricLabel(m, kind)}</th>)}
              <th className={th}>{'نسبة\nالحضور'}</th>
              {editable ? <th className={th} aria-label="إجراءات" /> : null}
            </tr>
          </thead>
          <tbody className="divide-y divide-line">
        {table.rows.map((row) => (
            <tr key={row.center_id} className={row.hidden ? 'opacity-50' : ''}>
              <td className="px-3 py-3 text-right font-bold text-navy">{row.center} {row.hidden ? <Badge>مخفي</Badge> : null}</td>
              {METRICS.map((m) => {
                const f = row.cells[m];
                return (
                  <td key={m} className={`${td} tabular-nums`}>
                    <span className="font-bold">{row.values[m]}</span>
                    {f.edited !== null ? (
                      <span className="mt-1 block text-xs text-ink-muted" title={[f.by, f.note].filter(Boolean).join(': ')}>
                        <span className="font-bold text-gold-700">معدّلة</span>، الموقع: {f.site}
                        {f.by ? <span className="block">{f.by}{f.at ? `، ${longDay(f.at.slice(0, 10))}` : ''}</span> : null}
                        {siteMoved(f) ? <span className="block font-bold text-warn-fg">تغيّرت قيمة الموقع (كانت {f.site_at_edit})</span> : null}
                      </span>
                    ) : null}
                  </td>
                );
              })}
              <td className={`${td} font-bold`}>{attendanceRate(row.values)}</td>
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
          <td className="px-3 py-3 text-right">المجموع</td>
          {METRICS.map((m) => <td key={m} className={`${td} tabular-nums`}>{table.total[m]}</td>)}
          <td className={td}>{attendanceRate(table.total)}</td>
          {editable ? <td /> : null}
        </tr>
          </tbody>
        </table>
      </div>
      {editable && editing ? (
        <div className="mt-3">
          <h4 className="mb-2 text-sm font-bold text-navy">تعديل أرقام {editing.center}</h4>
          <RowEditor key={`${editing.center_id}:${METRICS.map((m) => editing.values[m]).join()}`} reportId={reportId} kind={kind} row={editing} onClose={() => setOpen(null)} />
        </div>
      ) : null}
    </section>
  );
}
