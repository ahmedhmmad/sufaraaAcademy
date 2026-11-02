'use client';

import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import type { Account } from './FinanceForms';

interface Item { id: string; name: string; base: number; allowances: number; bonuses: number; deductions: number; advance: number; net: number }
interface Run { id: string; year: number; month: number; currency: string; status: string; total: number; items: Item[] }
export interface PayrollData { runs: Run[]; staff: { id: string; name: string; base: number | null; allowances: number | null; currency: string | null }[]; can_prepare: boolean; can_approve: boolean; can_pay: boolean }

const STATUS: Record<string, { label: string; tone: 'gold' | 'navy' | 'green' }> = {
  draft: { label: 'مسودة', tone: 'gold' },
  approved: { label: 'معتمد، بانتظار الصرف', tone: 'navy' },
  paid: { label: 'مصروف', tone: 'green' },
};

function ItemRow({ item, editable }: { item: Item; editable: boolean }) {
  const { busy, ready, run } = useAction();
  const [b, setB] = useState(String(item.bonuses));
  const [d, setD] = useState(String(item.deductions));
  return (
    <tr className="border-t border-line">
      <td className="px-2 py-1 font-bold">{item.name}</td>
      <td className="px-2 py-1 tabular-nums">{Number(item.base) + Number(item.allowances)}</td>
      <td className="px-2 py-1">{editable ? <input aria-label="مكافأة" dir="ltr" value={b} onChange={(e) => setB(e.target.value)} className={`${inputCls} w-24`} /> : item.bonuses}</td>
      <td className="px-2 py-1">{editable ? <input aria-label="خصم" dir="ltr" value={d} onChange={(e) => setD(e.target.value)} className={`${inputCls} w-24`} /> : item.deductions}</td>
      <td className="px-2 py-1 tabular-nums">{item.advance}</td>
      <td className="px-2 py-1 font-bold tabular-nums">{item.net}</td>
      <td className="px-2 py-1">{editable ? <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('set_payroll_item', { p_item: item.id, p_bonuses: Number(b), p_deductions: Number(d) }))}>حفظ</button> : null}</td>
    </tr>
  );
}

/** الرواتب: راتب كل موظف، ثم كشف شهري، ثم اعتماد، ثم صرف */
export function Payroll({ data, accounts }: { data: PayrollData; accounts: Account[] }) {
  const { busy, error, done, ready, run } = useAction();
  const currencies = [...new Set(accounts.map((a) => a.currency))];
  const [user, setUser] = useState('');
  const [base, setBase] = useState('');
  const [allow, setAllow] = useState('0');
  const [cur, setCur] = useState(currencies[0] ?? '');
  const [period, setPeriod] = useState(new Date().toISOString().slice(0, 7));
  const [box, setBox] = useState<Record<string, string>>({});
  const boxes = (c: string) => accounts.filter((a) => (a.subtype === 'treasury' || a.subtype === 'bank') && a.currency === c);

  return (
    <div className="space-y-4">
      {data.can_prepare ? (
        <>
          <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
            <Field label="الموظف" htmlFor="pr-u">
              <select id="pr-u" value={user} className={inputCls} onChange={(e) => { setUser(e.target.value); const s = data.staff.find((x) => x.id === e.target.value); setBase(String(s?.base ?? '')); setAllow(String(s?.allowances ?? 0)); }}>
                <option value="">اختر</option>
                {data.staff.map((s) => <option key={s.id} value={s.id}>{s.name}{s.base != null ? ` (${s.base})` : ''}</option>)}
              </select>
            </Field>
            <Field label="الراتب الأساسي" htmlFor="pr-b"><input id="pr-b" dir="ltr" value={base} onChange={(e) => setBase(e.target.value)} className={inputCls} /></Field>
            <Field label="البدلات" htmlFor="pr-a"><input id="pr-a" dir="ltr" value={allow} onChange={(e) => setAllow(e.target.value)} className={inputCls} /></Field>
            <Field label="العملة" htmlFor="pr-c">
              <select id="pr-c" value={cur} onChange={(e) => setCur(e.target.value)} className={inputCls}>{currencies.map((c) => <option key={c}>{c}</option>)}</select>
            </Field>
            <div className="self-end">
              <button type="button" className={btnGhost} disabled={busy || !ready || !user || !cur} onClick={() => run(() => rpc('set_compensation', { p_user: user, p_base: Number(base), p_allowances: Number(allow), p_currency: cur }), { success: 'حُفظ الراتب' })}>حفظ الراتب</button>
            </div>
          </div>
          <div className="flex flex-wrap items-end gap-3">
            <Field label="شهر الكشف" htmlFor="pr-m"><input id="pr-m" type="month" value={period} onChange={(e) => setPeriod(e.target.value)} className={inputCls} /></Field>
            <button type="button" className={btnPrimary} disabled={busy || !ready || !period || !cur} onClick={() => run(() => rpc('prepare_payroll', { p_year: Number(period.slice(0, 4)), p_month: Number(period.slice(5)), p_currency: cur }), { success: 'أُعدّ الكشف' })}>إعداد كشف الشهر</button>
          </div>
        </>
      ) : null}
      {data.runs.map((r) => {
        const st = STATUS[r.status]!;
        const t = box[r.id] ?? boxes(r.currency)[0]?.id ?? '';
        return (
          <div key={r.id} className="rounded-xl border border-line p-3 text-sm">
            <div className="mb-2 flex flex-wrap items-center gap-3">
              <b className="text-navy">كشف {r.year}-{r.month}</b>
              <span dir="ltr">{r.total} {r.currency}</span>
              <Badge tone={st.tone}>{st.label}</Badge>
              {r.status === 'draft' && data.can_approve ? <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('approve_payroll', { p_run: r.id }), { success: 'اعتُمد الكشف' })}>اعتماد الكشف</button> : null}
              {r.status === 'approved' && data.can_pay ? (
                <>
                  <select aria-label="الخزينة" value={t} onChange={(e) => setBox({ ...box, [r.id]: e.target.value })} className={`${inputCls} w-48`}>{boxes(r.currency).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select>
                  <button type="button" className={btnPrimary} disabled={busy || !ready || !t} onClick={() => run(() => rpc('pay_payroll', { p_run: r.id, p_treasury: t }), { success: 'صُرفت الرواتب' })}>صرف الرواتب</button>
                </>
              ) : null}
            </div>
            <div className="overflow-x-auto">
              <table className="w-full min-w-[40rem]">
                <thead><tr className="text-right text-xs text-gold-700"><th className="px-2">الموظف</th><th className="px-2">الراتب</th><th className="px-2">مكافأة</th><th className="px-2">خصم</th><th className="px-2">قسط سلفة</th><th className="px-2">الصافي</th><th /></tr></thead>
                <tbody>{r.items.map((i) => <ItemRow key={i.id} item={i} editable={r.status === 'draft' && data.can_prepare} />)}</tbody>
              </table>
            </div>
          </div>
        );
      })}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
