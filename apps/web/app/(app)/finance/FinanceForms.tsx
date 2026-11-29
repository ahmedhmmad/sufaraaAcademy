'use client';

import { MonthSelect } from '@/components/MonthSelect';
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface Account { id: string; code: string; name: string; type: string; subtype: string; currency: string; center: string | null; balance: number; can_disburse: boolean }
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

type Move = 'in' | 'out' | 'transfer';

/** عملية بلغة بسيطة: قبض أو صرف أو نقل بين خزينتين؛ ويُبنى القيد المحاسبي تلقائياً */
export function SimpleMoney({ accounts }: { accounts: Account[] }) {
  const { busy, error, done, ready, run } = useAction();
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
  const [move, setMove] = useState<Move>('in');
  const [selectedTreasury, setTreasury] = useState('');
  const [other, setOther] = useState('');
  const [amount, setAmount] = useState('');
  const [note, setNote] = useState('');
  const [date, setDate] = useState(new Date().toISOString().slice(0, 10));
  const sources = move === 'in' ? treasuries : treasuries.filter((a) => a.can_disburse);
  const t = sources.find((a) => a.id === selectedTreasury) ?? sources[0];
  const treasury = t?.id ?? '';
  const options =
    move === 'transfer'
      ? treasuries.filter((a) => a.id !== treasury && a.currency === t?.currency && (t?.center !== null || a.center !== null))
      : accounts.filter((a) => a.currency === t?.currency && a.type === (move === 'in' ? 'income' : 'expense'));
  const pick = (m: Move) => { setMove(m); setOther(''); };
  const lines =
    move === 'in'
      ? [{ account_id: treasury, debit: amount }, { account_id: other, credit: amount }]
      : [{ account_id: other, debit: amount }, { account_id: treasury, credit: amount }];
  const tabs: [Move, string][] = [['in', 'استلام مبلغ'], ['out', 'صرف مبلغ'], ['transfer', 'نقل بين خزينتين']];
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap gap-2">
        {tabs.map(([m, l]) => (
          <button key={m} type="button" className={move === m ? btnPrimary : btnGhost} onClick={() => pick(m)}>
            {l}
          </button>
        ))}
      </div>
      {move === 'transfer' && t?.center === null ? <a className="text-sm font-bold text-navy underline" href="/finance?tab=transfers">
        التحويل بين صناديق الأكاديمية
      </a> : null}
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <Field label={move === 'transfer' ? 'من خزينة' : 'الخزينة'} htmlFor="sm-t">
          <select id="sm-t" value={treasury} onChange={(e) => { setTreasury(e.target.value); setOther(''); }} className={inputCls}>
            {sources.map((a) => <option key={a.id} value={a.id}>{a.name} ({a.currency})</option>)}
          </select>
        </Field>
        <Field label={move === 'transfer' ? 'إلى خزينة' : move === 'in' ? 'نوع الوارد' : 'بند الصرف'} htmlFor="sm-o">
          <select id="sm-o" value={other} onChange={(e) => setOther(e.target.value)} className={inputCls}>
            <option value="">اختر</option>
            {options.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select>
        </Field>
        <Field label={`المبلغ${t ? ` (${t.currency})` : ''}`} htmlFor="sm-a">
          <input id="sm-a" dir="ltr" inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} className={inputCls} />
        </Field>
        <Field label="التاريخ" htmlFor="sm-d">
          <input id="sm-d" type="date" value={date} onChange={(e) => setDate(e.target.value)} className={inputCls} />
        </Field>
        <Field label="ملاحظة" htmlFor="sm-n" hint="مثل: تبرع فاعل خير، فاتورة كهرباء">
          <input id="sm-n" value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} className={inputCls} />
        </Field>
      </div>
      <button
        type="button"
        className={btnPrimary}
        disabled={busy || !ready || !treasury || !other || !(Number(amount) > 0) || note.trim().length < 2}
        onClick={() =>
          run(() => rpc('post_journal_entry', { p_date: date, p_currency: t!.currency, p_description: note, p_lines: lines, p_client_op_id: crypto.randomUUID() }), {
            success: 'سُجّلت العملية',
            onOk: () => { setAmount(''); setNote(''); setOther(''); },
          })
        }
      >
        تسجيل العملية
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

/** إقفال شهر يمنع تسجيل أي عملية بتاريخه (D94) */
export function PeriodClose({ closed }: { closed: { year: number; month: number }[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [m, setM] = useState(new Date().toISOString().slice(0, 7));
  const set = (year: number, month: number, on: boolean) => run(() => rpc('set_period_status', { p_year: year, p_month: month, p_closed: on }), { success: on ? 'أُقفل الشهر' : 'أُعيد فتح الشهر' });
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-end gap-2">
        <Field label="إقفال شهر" htmlFor="pc-m">
          <MonthSelect id="pc-m" value={m} onChange={setM} className={inputCls} />
        </Field>
        <button type="button" className={btnPrimary} disabled={busy || !ready || !m} onClick={() => {
          if (window.confirm(`إقفال شهر ${m} يمنع تسجيل حركات بتاريخه. هل تريد إقفاله؟`)) {
            void set(Number(m.slice(0, 4)), Number(m.slice(5)), true);
          }
        }}>
          إقفال
        </button>
      </div>
      {closed.length ? (
        <ul className="flex flex-wrap gap-2 text-sm">
          {closed.map((c) => (
            <li key={`${c.year}-${c.month}`} className="flex items-center gap-2 rounded-xl border border-line px-3 py-1">
              {c.year}-{c.month}
              <button type="button" className="font-bold text-gold-700" disabled={busy || !ready} onClick={() => {
                if (window.confirm(`إعادة فتح شهر ${c.year}-${c.month} تتيح تسجيل حركات بتاريخه. هل تريد فتحه؟`)) {
                  void set(c.year, c.month, false);
                }
              }}>
                إعادة فتح
              </button>
            </li>
          ))}
        </ul>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export function ReverseEntry({ id }: { id: string }) {
  const { busy, done, error, ready, run } = useAction();
  const [reason, setReason] = useState('');
  return (
    <div className="space-y-2 border-t border-line pt-3">
      <p className="text-sm text-ink-muted">يُسجّل قيد عكسي مع الاحتفاظ بالقيد الأصلي.</p>
      <Field label="سبب العكس" htmlFor={`entry-reason-${id}`}>
        <input id={`entry-reason-${id}`} value={reason} onChange={(e) => setReason(e.target.value)} className={inputCls} />
      </Field>
      <button type="button" className={btnDanger} disabled={busy || !ready || reason.trim().length < 3} onClick={() => run(() => rpc('reverse_journal_entry', { p_entry: id, p_reason: reason }), { success: 'عُكس القيد' })}>
        تأكيد عكس القيد
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
