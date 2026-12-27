'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnGhost, btnGold, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { draftLoss, factsTime, PERIOD_AR, SCOPE_AR, statusLabel, type PeriodType, type Scope } from '@/lib/reports/weekly-admin';
import { useAction } from '@/lib/use-action';

export interface Existing {
  id: string; period_type: PeriodType; week_start: string; scope: Scope; status: 'draft' | 'approved'; printed_at: string | null;
  version: number; facts_at: string; works: number; edits: number; can_delete: boolean;
}

/** لكل دورية وفترة ونطاق تقرير واحد (spec/128): الموجود يُفتح، ومسودته يُبدأ من جديد بدلها (D293)، وغيره يُنشأ */
export function NewReport({ periods, existing, scopes }: { periods: Record<PeriodType, { start: string; label: string }[]>; existing: Existing[]; scopes: Scope[] }) {
  const router = useRouter();
  const [type, setType] = useState<PeriodType>('week');
  const [start, setStart] = useState(periods.week[0]!.start);
  const [scope, setScope] = useState<Scope>(scopes[0]!);
  const { busy, error, ready, run } = useAction();
  const found = existing.find((r) => r.period_type === type && r.week_start === start && r.scope === scope);
  const go = () => {
    if (found) { router.push(`/reports/weekly/${found.id}`); return; }
    void run(() => rpc<{ id: string }>('create_weekly_admin_report', { p_week_start: start, p_period_type: type, p_scope: scope }), { refresh: false, onOk: (d) => router.push(`/reports/weekly/${d.id}`) });
  };
  const restart = (r: Existing) => {
    if (!window.confirm(`البدء من جديد: تُنشأ مسودة جديدة للفترة نفسها بأرقام الموقع الآن. ${draftLoss(r)}`)) return;
    void run(() => rpc<{ id: string }>('restart_weekly_admin_report', { p_report: r.id, p_version: r.version }), { refresh: false, onOk: (d) => router.push(`/reports/weekly/${d.id}`) });
  };
  return (
    <div className="space-y-3">
      <div className="grid items-end gap-3 md:grid-cols-[9rem_1fr_13rem_auto]">
        <Field label="الدورية" htmlFor="wr-type">
          <select id="wr-type" className={inputCls} disabled={!ready || busy} value={type} onChange={(e) => { const t = e.target.value as PeriodType; setType(t); setStart(periods[t][0]!.start); }}>
            {(Object.keys(PERIOD_AR) as PeriodType[]).map((k) => <option key={k} value={k}>{PERIOD_AR[k].adj.replace(/^ال/, '')}</option>)}
          </select>
        </Field>
        <Field label={PERIOD_AR[type].noun} htmlFor="wr-start">
          <select id="wr-start" className={inputCls} disabled={!ready || busy} value={start} onChange={(e) => setStart(e.target.value)}>
            {periods[type].map((w) => <option key={w.start} value={w.start}>{w.label}</option>)}
          </select>
        </Field>
        <Field label="النطاق" htmlFor="wr-scope">
          <select id="wr-scope" className={inputCls} disabled={!ready || busy} value={scope} onChange={(e) => setScope(e.target.value as Scope)}>
            {scopes.map((k) => <option key={k} value={k}>{SCOPE_AR[k]}</option>)}
          </select>
        </Field>
        <button type="button" className={btnGold} disabled={busy || !ready} onClick={go}>{busy ? 'جارٍ جلب الأرقام…' : found ? 'فتح التقرير الموجود' : 'إنشاء التقرير'}</button>
      </div>
      {found ? (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-gold-soft p-3 text-sm text-navy">
          <span className="flex-1"><b>{statusLabel(found)}</b>، آخر تحديث للأرقام: {factsTime(found.facts_at)}</span>
          {found.can_delete ? <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => restart(found)}>البدء من جديد</button> : null}
        </div>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
