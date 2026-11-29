'use client';

import { useState } from 'react';
import Link from 'next/link';
import { Badge, btnDanger, btnGhost, btnPrimary, Empty, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import type { Account, CenterOpt } from './FinanceForms';

export interface Expense { id: string; title: string; amount: number; currency: string; status: string; center: string; requested_by: string | null; decided_by: string | null; from_request: boolean }
export interface OpenRequest { id: string; title: string; number: string; amount: number; center: string; center_id: string; currency: string }

const STATUS: Record<string, { label: string; tone: 'gold' | 'navy' | 'green' | 'red' }> = {
  pending: { label: 'بانتظار الموافقة', tone: 'gold' },
  approved: { label: 'معتمد، بانتظار الصرف', tone: 'navy' },
  paid: { label: 'مصروف', tone: 'green' },
  rejected: { label: 'مرفوض', tone: 'red' },
};

/** المصروفات: طلب، ثم موافقة، ثم صرف من خزينة؛ والطلبية المعتمدة تتحول إلى مصروف بضغطة */
export function Expenses({ expenses, requests, accounts, centers, canDecide, canPay, status }: { expenses: Expense[]; requests: OpenRequest[]; accounts: Account[]; centers: CenterOpt[]; canDecide: boolean; canPay: boolean; status?: string }) {
  const { busy, error, done, ready, run } = useAction();
  const [center, setCenter] = useState('');
  const [title, setTitle] = useState('');
  const [amount, setAmount] = useState('');
  const [item, setItem] = useState('');
  const [treasury, setTreasury] = useState<Record<string, string>>({});
  const cur = centers.find((c) => c.id === center)?.currency;
  const items = (c?: string) => accounts.filter((a) => a.type === 'expense' && a.currency === c);
  const boxes = (c: string) => accounts.filter((a) => a.can_disburse && (a.subtype === 'treasury' || a.subtype === 'bank') && a.currency === c);

  const active = status && Object.hasOwn(STATUS, status) ? status : null;
  const shown = active ? expenses.filter((expense) => expense.status === active) : expenses;
  return (
    <div className="space-y-4">
      {centers.length ? (
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
          <Field label="المركز" htmlFor="ex-c">
            <select id="ex-c" value={center} onChange={(e) => { setCenter(e.target.value); setItem(''); }} className={inputCls}>
              <option value="">اختر</option>
              {centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>
          <Field label="البيان" htmlFor="ex-t">
            <input id="ex-t" value={title} maxLength={200} onChange={(e) => setTitle(e.target.value)} className={inputCls} />
          </Field>
          <Field label="المبلغ" htmlFor="ex-a">
            <input id="ex-a" dir="ltr" inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} className={inputCls} />
          </Field>
          <Field label="بند الصرف" htmlFor="ex-i">
            <select id="ex-i" value={item} onChange={(e) => setItem(e.target.value)} className={inputCls}>
              <option value="">اختر</option>
              {items(cur).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select>
          </Field>
          <div className="self-end">
            <button
              type="button"
              className={btnPrimary}
              disabled={busy || !ready || !center || !item || title.trim().length < 2 || !(Number(amount) > 0)}
              onClick={() => run(() => rpc('create_expense', { p_center: center, p_title: title, p_amount: Number(amount), p_account: item }), { success: 'أُرسل المصروف للموافقة', onOk: () => { setTitle(''); setAmount(''); } })}
            >
              طلب مصروف
            </button>
          </div>
        </div>
      ) : null}

      {requests.length ? (
        <div className="rounded-xl border border-line p-3 text-sm">
          <b className="text-navy">طلبيات معتمدة بلا مصروف</b>
          <ul className="mt-2 space-y-2">
            {requests.map((r) => {
              const first = items(r.currency)[0];
              return (
                <li key={r.id} className="flex flex-wrap items-center justify-between gap-2">
                  <span>{r.number} · {r.title} · {r.center} · <span dir="ltr">{r.amount} {r.currency}</span></span>
                  <button type="button" className={btnGhost} disabled={busy || !ready || !first} onClick={() => run(() => rpc('create_expense', { p_center: r.center_id, p_title: r.title, p_amount: r.amount, p_account: first!.id, p_request: r.id }), { success: 'حُوّلت إلى مصروف' })}>
                    تحويل إلى مصروف
                  </button>
                </li>
              );
            })}
          </ul>
        </div>
      ) : null}

      {active ? <div className="flex flex-wrap items-center gap-3"><Badge tone={STATUS[active]!.tone}>{STATUS[active]!.label}</Badge>
        <Link className="text-sm font-bold text-navy underline" href="/finance?tab=expenses-legacy">عرض كل المصروفات السابقة</Link></div> : null}
      {shown.length ? (
        <ul className="divide-y divide-line rounded-xl border border-line text-sm">
          {shown.map((x) => {
            const st = STATUS[x.status]!;
            const t = treasury[x.id] ?? boxes(x.currency)[0]?.id ?? '';
            return (
              <li key={x.id} className="flex flex-wrap items-center gap-3 px-3 py-2">
                <span className="flex-1">
                  <b className="text-navy">{x.title}</b> · {x.center} · <span dir="ltr">{x.amount} {x.currency}</span>
                  {x.decided_by ? <span className="text-ink-muted"> · قرار {x.decided_by}</span> : null}
                </span>
                <Badge tone={st.tone}>{st.label}</Badge>
                {x.status === 'pending' && canDecide ? (
                  <>
                    <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('decide_expense', { p_expense: x.id, p_approve: true }))}>موافقة</button>
                    <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => run(() => rpc('decide_expense', { p_expense: x.id, p_approve: false }))}>رفض</button>
                  </>
                ) : null}
                {x.status === 'approved' && canPay ? (
                  <>
                    <select aria-label="الخزينة" value={t} onChange={(e) => setTreasury({ ...treasury, [x.id]: e.target.value })} className={`${inputCls} w-48`}>
                      {boxes(x.currency).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
                    </select>
                    <button type="button" className={btnPrimary} disabled={busy || !ready || !t} onClick={() => run(() => rpc('pay_expense', { p_expense: x.id, p_treasury: t }), { success: 'صُرف المبلغ' })}>صرف</button>
                  </>
                ) : null}
              </li>
            );
          })}
        </ul>
      ) : <Empty>لا توجد مصروفات ضمن هذه الحالة.</Empty>}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
