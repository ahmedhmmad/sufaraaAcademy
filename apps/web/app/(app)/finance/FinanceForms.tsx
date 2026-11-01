'use client';

import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface Account { id: string; code: string; name: string; type: string; subtype: string; currency: string; center: string | null; balance: number }
export interface CenterOpt { id: string; name: string; currency: string }

/** إعداد الدليل لعملة، وخزينة اختيارية لمركز (D8) */
export function FinanceSetup({ centers }: { centers: CenterOpt[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [currency, setCurrency] = useState('');
  const [center, setCenter] = useState('');
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-end gap-3">
        <Field label="رمز العملة" htmlFor="fn-cur" hint="ISO، مثل ILS أو USD">
          <input id="fn-cur" dir="ltr" maxLength={3} value={currency} onChange={(e) => setCurrency(e.target.value.toUpperCase())} className={`${inputCls} w-28`} />
        </Field>
        <button type="button" className={btnPrimary} disabled={busy || !ready || currency.length !== 3} onClick={() => run(() => rpc('seed_chart', { p_currency: currency }), { success: 'أُعدّ الدليل والخزينة المركزية' })}>
          إعداد دليل العملة
        </button>
        <Field label="خزينة لمركز" htmlFor="fn-center">
          <select id="fn-center" value={center} onChange={(e) => setCenter(e.target.value)} className={inputCls}>
            <option value="">اختر المركز</option>
            {centers.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name} ({c.currency})
              </option>
            ))}
          </select>
        </Field>
        <button type="button" className={btnGhost} disabled={busy || !ready || !center} onClick={() => run(() => rpc('create_center_treasury', { p_center: center }), { success: 'أُنشئت خزينة المركز' })}>
          إنشاء الخزينة
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

interface Line { account_id: string; debit: string; credit: string }
const empty: Line = { account_id: '', debit: '', credit: '' };

/** قيد يدوي بعملة واحدة؛ التوازن يُفرض في الخادم أيضاً */
export function JournalForm({ accounts }: { accounts: Account[] }) {
  const { busy, error, done, ready, run } = useAction();
  const currencies = [...new Set(accounts.map((a) => a.currency))];
  const [currency, setCurrency] = useState(currencies[0] ?? '');
  const [date, setDate] = useState(new Date().toISOString().slice(0, 10));
  const [desc, setDesc] = useState('');
  const [lines, setLines] = useState<Line[]>([{ ...empty }, { ...empty }]);
  const options = accounts.filter((a) => a.currency === currency);
  const sum = (k: 'debit' | 'credit') => lines.reduce((n, l) => n + Number(l[k] || 0), 0);
  const balanced = sum('debit') > 0 && Math.abs(sum('debit') - sum('credit')) < 0.0005;
  const patch = (i: number, p: Partial<Line>) => setLines(lines.map((l, j) => (j === i ? { ...l, ...p } : l)));

  return (
    <div className="space-y-3">
      <div className="grid gap-3 sm:grid-cols-3">
        <Field label="العملة" htmlFor="je-cur">
          <select id="je-cur" value={currency} onChange={(e) => { setCurrency(e.target.value); setLines([{ ...empty }, { ...empty }]); }} className={inputCls}>
            {currencies.map((c) => <option key={c}>{c}</option>)}
          </select>
        </Field>
        <Field label="التاريخ" htmlFor="je-date">
          <input id="je-date" type="date" value={date} onChange={(e) => setDate(e.target.value)} className={inputCls} />
        </Field>
        <Field label="البيان" htmlFor="je-desc">
          <input id="je-desc" value={desc} maxLength={500} onChange={(e) => setDesc(e.target.value)} className={inputCls} />
        </Field>
      </div>
      {lines.map((l, i) => (
        <div key={i} className="flex flex-wrap gap-2">
          <select aria-label="الحساب" value={l.account_id} onChange={(e) => patch(i, { account_id: e.target.value })} className={`${inputCls} min-w-64 flex-1`}>
            <option value="">اختر الحساب</option>
            {options.map((a) => (
              <option key={a.id} value={a.id}>
                {a.code} {a.name}
              </option>
            ))}
          </select>
          <input aria-label="مدين" placeholder="مدين" dir="ltr" inputMode="decimal" value={l.debit} onChange={(e) => patch(i, { debit: e.target.value, credit: '' })} className={`${inputCls} w-32`} />
          <input aria-label="دائن" placeholder="دائن" dir="ltr" inputMode="decimal" value={l.credit} onChange={(e) => patch(i, { credit: e.target.value, debit: '' })} className={`${inputCls} w-32`} />
        </div>
      ))}
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnGhost} onClick={() => setLines([...lines, { ...empty }])}>
          إضافة سطر
        </button>
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready || !balanced || desc.trim().length < 2 || lines.some((l) => !l.account_id)}
          onClick={() =>
            run(() => rpc('post_journal_entry', { p_date: date, p_currency: currency, p_description: desc, p_lines: lines, p_client_op_id: crypto.randomUUID() }), {
              success: 'رُحّل القيد',
              onOk: () => {
                setDesc('');
                setLines([{ ...empty }, { ...empty }]);
              },
            })
          }
        >
          ترحيل القيد
        </button>
        <span className="text-sm text-ink-muted" dir="ltr">{sum('debit')} / {sum('credit')}</span>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export function ReverseEntry({ id }: { id: string }) {
  const { busy, error, ready, run } = useAction();
  const [reason, setReason] = useState('');
  return (
    <div className="flex items-center gap-1">
      <input aria-label="سبب العكس" placeholder="السبب" value={reason} onChange={(e) => setReason(e.target.value)} className={`${inputCls} w-28`} />
      <button type="button" className={btnDanger} disabled={busy || !ready || reason.trim().length < 3} onClick={() => run(() => rpc('reverse_journal_entry', { p_entry: id, p_reason: reason }))}>
        عكس
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
