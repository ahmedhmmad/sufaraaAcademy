'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { PdfDownload } from '@/components/PdfDownload';
import { btnDanger, btnGhost, btnGold, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc, type Result } from '@/lib/client-api';
import { draftLoss, factsTime, kindTables, pendingSteps, pendingWorks, PERIOD_AR, periodLabel, SCOPE_AR, STATUS_AR, toggleHidden, type SourceWork, type StepRow, type WeeklyReport, type WorkRow, type WorkStatus } from '@/lib/reports/weekly-admin';
import { useAction } from '@/lib/use-action';
import { FactsTable } from './FactsTable';

const area = 'w-full rounded-xl border-[1.5px] border-line bg-white p-2.5 text-sm text-ink focus:border-gold focus:outline-none focus:ring-[3px] focus:ring-gold/20 disabled:bg-navy-50';
const newWork = (): WorkRow => ({ title: '', details: '', status: 'done' });
const newStep = (): StepRow => ({ title: '', owner: '', due: '' });

function RowTools({ i, n, move, remove }: { i: number; n: number; move: (to: number) => void; remove: () => void }) {
  const cls = 'h-9 rounded-lg px-2 text-xs font-bold text-navy hover:bg-navy-50 disabled:opacity-40';
  return (
    <div className="flex items-center gap-1">
      <button type="button" className={cls} disabled={i === 0} onClick={() => move(i - 1)} aria-label={`رفع الصف ${i + 1}`}>▲</button>
      <button type="button" className={cls} disabled={i === n - 1} onClick={() => move(i + 1)} aria-label={`إنزال الصف ${i + 1}`}>▼</button>
      <button type="button" className={cls} onClick={remove}>حذف</button>
    </div>
  );
}

/** نسخة التقرير تُتابَع هنا: كل عملية ترسل النسخة التي يراها المستخدم وتستلم الجديدة، فلا يمحو حفظٌ حفظَ مستخدم آخر */
export function WeeklyEditor({ report }: { report: WeeklyReport }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [version, setVersion] = useState(report.version);
  const [summary, setSummary] = useState(report.summary ?? '');
  const [notes, setNotes] = useState(report.notes ?? '');
  const [works, setWorks] = useState<WorkRow[]>(report.works.length ? report.works : [newWork()]);
  const [steps, setSteps] = useState<StepRow[]>(report.next_steps.length ? report.next_steps : [newStep()]);
  const [dirty, setDirty] = useState(false);
  const [reason, setReason] = useState('');
  const editable = report.status === 'draft';
  // قبل اكتمال التحميل تختلط الكتابة بالنص المحفوظ
  const locked = !editable || !ready;

  useEffect(() => {
    if (!dirty) return;
    const warn = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [dirty]);

  const act = (name: string, args: Record<string, unknown>, success: string, onOk?: () => void) =>
    run(() => rpc<{ version: number }>(name, { p_report: report.id, p_version: version, ...args }) as Promise<Result<{ version: number }>>, {
      success, onOk: (d) => { setVersion(d.version); onOk?.(); },
    });
  const save = () => act('save_weekly_admin_report', { p_summary: summary, p_works: works, p_next_steps: steps, p_notes: notes }, 'حُفظ التقرير', () => setDirty(false));

  const remove = () => {
    if (!window.confirm(`حذف مسودة التقرير؟ ${draftLoss({ works: report.works.length, edits: report.edits })}`)) return;
    void run(() => rpc<{ ok: boolean }>('delete_weekly_admin_report', { p_report: report.id, p_version: version }), {
      refresh: false, onOk: () => { setDirty(false); router.push('/reports/weekly'); router.refresh(); },
    });
  };

  const edit = <T,>(set: (fn: (rows: T[]) => T[]) => void) => ({
    patch: (i: number, p: Partial<T>) => { set((rows) => rows.map((x, k) => (k === i ? { ...x, ...p } : x))); setDirty(true); },
    add: (row: T) => { set((rows) => [...rows, row]); setDirty(true); },
    remove: (i: number) => { set((rows) => rows.filter((_, k) => k !== i)); setDirty(true); },
    move: (i: number, to: number) => { set((rows) => { const c = [...rows]; const [x] = c.splice(i, 1); c.splice(to, 0, x!); return c; }); setDirty(true); },
  });
  const w = edit<WorkRow>(setWorks);
  const s = edit<StepRow>(setSteps);
  const carried = editable ? pendingSteps(report.previous_steps, works) : [];
  const carry = (p: StepRow) => {
    setWorks((rows) => [...rows.filter((x) => x.title.trim() || x.details.trim()), { title: p.title, details: '', status: 'done' }]);
    setDirty(true);
  };
  const source = editable ? pendingWorks(report.source_works, works) : [];
  const take = (list: SourceWork[]) => {
    setWorks((rows) => [...rows.filter((x) => x.title.trim() || x.details.trim()), ...list.map(({ title, details, status }) => ({ title, details, status }))].slice(0, 40));
    setDirty(true);
  };
  const tables = kindTables(report);
  const noun = PERIOD_AR[report.period_type].noun;
  const hide = (key: string) => act('set_weekly_admin_hidden', { p_hidden: toggleHidden(report.hidden, key) }, 'حُدِّث الظهور في التقرير');

  return (
    <div className="space-y-6">
      {report.reopen_reason ? <Notice>أُعيد فتح التقرير: {report.reopen_reason}</Notice> : null}

      <Card title="الملخص">
        <textarea aria-label="الملخص" rows={3} maxLength={2000} className={area} disabled={locked} value={summary} onChange={(e) => { setSummary(e.target.value); setDirty(true); }} />
      </Card>

      <Card title="الأعمال المنجزة">
        {carried.length ? (
          <div className="mb-4 rounded-xl bg-gold-soft p-3">
            <p className="mb-2 text-sm font-bold text-gold-700">من متابعة التقرير السابق، اضغط لنقل البند إلى أعمال هذا التقرير:</p>
            <div className="flex flex-wrap gap-2">
              {carried.map((p, i) => <button key={i} type="button" className={btnGhost} onClick={() => carry(p)}>+ {p.title}</button>)}
            </div>
          </div>
        ) : null}
        {source.length ? (
          <details className="mb-4 rounded-xl border border-line p-3">
            <summary className="cursor-pointer text-sm font-bold text-navy">أضف أعمالاً من التقارير السابقة ({source.length})</summary>
            <p className="my-2 text-xs text-ink-muted">تُنسخ إلى هذا التقرير ولا يتغير التقرير المصدر. الحد 40 عملاً.</p>
            <ul className="space-y-2">
              {source.map((x, i) => (
                <li key={i} className="flex flex-wrap items-start justify-between gap-2 rounded-lg bg-navy-50 p-2 text-sm">
                  <span className="min-w-0 flex-1"><b className="text-navy">{x.title}</b>{x.details ? <span className="block text-ink-muted">{x.details}</span> : null}
                    <span className="block text-xs text-gold-700">{periodLabel(x.period_type, x.start, x.end)}، {SCOPE_AR[x.scope]}</span></span>
                  <button type="button" className={btnGhost} disabled={locked || works.length >= 40} onClick={() => take([x])}>+ إضافة</button>
                </li>
              ))}
            </ul>
            {source.length > 1 ? <button type="button" className={`${btnGhost} mt-3`} disabled={locked || works.length >= 40} onClick={() => take(source)}>إضافة الكل</button> : null}
          </details>
        ) : null}
        <ol className="space-y-3">
          {works.map((x, i) => (
            <li key={i} className="grid gap-2 rounded-xl border border-line p-3 md:grid-cols-[14rem_1fr_8rem_auto] md:items-start">
              <input aria-label={`العمل ${i + 1}`} placeholder="العمل" maxLength={200} className={inputCls} disabled={locked} value={x.title} onChange={(e) => w.patch(i, { title: e.target.value })} />
              <textarea aria-label={`تفاصيل العمل ${i + 1}`} placeholder="التفاصيل والنتيجة" rows={2} maxLength={1000} className={area} disabled={locked} value={x.details} onChange={(e) => w.patch(i, { details: e.target.value })} />
              <select aria-label={`حالة العمل ${i + 1}`} className={inputCls} disabled={locked} value={x.status} onChange={(e) => w.patch(i, { status: e.target.value as WorkStatus })}>
                {Object.entries(STATUS_AR).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
              </select>
              {editable ? <RowTools i={i} n={works.length} move={(to) => w.move(i, to)} remove={() => w.remove(i)} /> : null}
            </li>
          ))}
        </ol>
        {editable && works.length < 40 ? <button type="button" className={`${btnGhost} mt-3`} onClick={() => w.add(newWork())}>+ إضافة عمل</button> : null}
      </Card>

      <Card
        title="أرقام الموقع"
        action={editable ? <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => act('refresh_weekly_admin_facts', {}, 'حُدِّثت الأرقام من الموقع، وبقيت القيم المعدّلة')}>تحديث الأرقام من الموقع</button> : undefined}
      >
        <p className="mb-4 text-xs leading-6 text-ink-muted">
          جُلبت في {factsTime(report.facts_at)}. التعديل هنا داخل التقرير وحده، ولا يغيّر سجلات الحضور ولا الحلقات.
          {report.period_type === 'week' ? null : <> وتشمل كل ما عمل خلال {noun} ولو انتهى بعدها، وما لا مصدر له في الموقع يظهر «—» فاكتبه من إفادة المراكز.</>}
        </p>
        <div className="space-y-6">
          {tables.flatMap((t) => t.views.filter((v) => v.hideKey === t.kind || !t.hidden).map((v) => (
            <FactsTable key={`${t.kind}:${v.key}`} reportId={report.id} table={t} view={v} editable={editable} busy={busy} onHide={hide} />
          )))}
        </div>
      </Card>

      <Card title="المتابعة في الفترة القادمة">
        <ol className="space-y-3">
          {steps.map((x, i) => (
            <li key={i} className="grid gap-2 rounded-xl border border-line p-3 md:grid-cols-[1fr_12rem_10rem_auto]">
              <input aria-label={`المطلوب ${i + 1}`} placeholder="المطلوب" maxLength={200} className={inputCls} disabled={locked} value={x.title} onChange={(e) => s.patch(i, { title: e.target.value })} />
              <input aria-label={`المسؤول ${i + 1}`} placeholder="المسؤول (اختياري)" maxLength={120} className={inputCls} disabled={locked} value={x.owner} onChange={(e) => s.patch(i, { owner: e.target.value })} />
              <input aria-label={`الموعد ${i + 1}`} placeholder="الموعد (اختياري)" maxLength={60} className={inputCls} disabled={locked} value={x.due} onChange={(e) => s.patch(i, { due: e.target.value })} />
              {editable ? <RowTools i={i} n={steps.length} move={(to) => s.move(i, to)} remove={() => s.remove(i)} /> : null}
            </li>
          ))}
        </ol>
        {editable && steps.length < 40 ? <button type="button" className={`${btnGhost} mt-3`} onClick={() => s.add(newStep())}>+ إضافة بند</button> : null}
      </Card>

      <Card title="ملاحظات واحتياجات">
        <textarea aria-label="ملاحظات واحتياجات" rows={3} maxLength={2000} className={area} disabled={locked} value={notes} onChange={(e) => { setNotes(e.target.value); setDirty(true); }} />
      </Card>

      <div className="space-y-3 rounded-2xl border border-line bg-white p-4 shadow-card">
        {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
        <div className="flex flex-wrap items-center gap-3">
          {editable ? <button type="button" className={btnPrimary} disabled={busy || !ready || !dirty} onClick={save}>{busy ? 'جارٍ التنفيذ…' : 'حفظ'}</button> : null}
          {dirty ? <span className="text-sm font-bold text-warn-fg">تعديلات لم تُحفظ: احفظ قبل PDF والاعتماد</span> : (
            <>
              <PdfDownload path={`/weekly-report-print/${report.id}`} />
              {report.period_type === 'week' ? null : <a href={`/reports/weekly/${report.id}/excel`} className={btnGhost}>تنزيل Excel</a>}
              <a href={`/weekly-report-print/${report.id}?auto=1`} target="_blank" rel="noopener" className={btnGhost}>نسخة للطباعة</a>
              {editable && report.can_approve ? (
                <button type="button" className={btnGold} disabled={busy || !ready || !report.works.length} onClick={() => act('approve_weekly_admin_report', {}, 'اعتُمد التقرير')}>اعتماد التقرير</button>
              ) : null}
            </>
          )}
          {editable && report.can_delete ? <button type="button" className={`${btnDanger} ms-auto`} disabled={busy || !ready} onClick={remove}>حذف المسودة</button> : null}
        </div>
        {editable && !dirty && report.can_approve && !report.works.length ? <p className="text-xs text-ink-muted">الاعتماد بعد إضافة عمل واحد على الأقل.</p> : null}
        {!editable && report.can_approve ? (
          <div className="flex flex-wrap items-end gap-3 border-t border-line pt-3">
            <div className="w-full max-w-md">
              <Field label="سبب إعادة الفتح" htmlFor="wr-reason">
                <input id="wr-reason" maxLength={500} className={inputCls} value={reason} onChange={(e) => setReason(e.target.value)} />
              </Field>
            </div>
            <button type="button" className={btnGhost} disabled={busy || !ready || reason.trim().length < 3} onClick={() => act('reopen_weekly_admin_report', { p_reason: reason }, 'أُعيد فتح التقرير')}>إعادة فتح التقرير</button>
          </div>
        ) : null}
      </div>
    </div>
  );
}
