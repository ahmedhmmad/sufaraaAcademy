'use client';

import { useState } from 'react';
import Link from 'next/link';
import { FinanceLaunch } from './FinanceDialog';
import { Badge, btnDanger, btnPrimary, Empty, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import type { Account } from './FinanceForms';

export interface Reward { id: string; student: string; center: string; reason: string; amount: number; currency: string; status: string }
export interface Advance { id: string; name: string; amount: number; remaining: number; currency: string; installments: number; status: string }
export interface RA { rewards: Reward[]; advances: Advance[]; staff: { id: string; name: string }[]; can_decide: boolean; can_pay: boolean }

const STATUS: Record<string, { label: string; tone: 'gold' | 'navy' | 'green' | 'red' }> = {
  proposed: { label: 'مقترحة', tone: 'gold' },
  approved: { label: 'معتمدة، بانتظار الصرف', tone: 'navy' },
  paid: { label: 'مصروفة', tone: 'green' },
  rejected: { label: 'مرفوضة', tone: 'red' },
};

export function Rewards({ data, accounts, students, canPropose, status }: {
  data: RA; accounts: Account[]; students: { id: string; name: string }[]; canPropose: boolean; status?: string;
}) {
  const { busy, error, done, ready, run } = useAction();
  const [student, setStudent] = useState('');
  const [amount, setAmount] = useState('');
  const [reason, setReason] = useState('');
  const [box, setBox] = useState<Record<string, string>>({});
  const boxes = (c: string) => accounts.filter((a) => a.can_disburse && (a.subtype === 'treasury' || a.subtype === 'bank') && a.currency === c);
  const active = status && Object.hasOwn(STATUS, status) ? status : null;
  const shown = active ? data.rewards.filter((reward) => reward.status === active) : data.rewards;
  return (
    <div className="space-y-4">
      {canPropose ? <details>
        <summary className="min-h-11 cursor-pointer py-2 text-sm font-bold text-navy">اقتراح مكافأة</summary>
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <Field label="الطالب" htmlFor="rw-s">
          <select id="rw-s" value={student} onChange={(e) => setStudent(e.target.value)} className={inputCls}>
            <option value="">اختر</option>
            {students.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
        </Field>
        <Field label="المبلغ" htmlFor="rw-a">
          <input id="rw-a" dir="ltr" inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} className={inputCls} />
        </Field>
        <Field label="السبب" htmlFor="rw-r">
          <input id="rw-r" value={reason} maxLength={300} onChange={(e) => setReason(e.target.value)} className={inputCls} />
        </Field>
        <div className="self-end">
          <button type="button" className={btnPrimary} disabled={busy || !ready || !student || !(Number(amount) > 0) || reason.trim().length < 3}
            onClick={() => run(() => rpc('propose_reward', { p_student: student, p_amount: Number(amount), p_reason: reason }), { success: 'أُرسل الاقتراح', onOk: () => { setAmount(''); setReason(''); } })}>
            اقتراح مكافأة
          </button>
        </div>
        </div>
      </details> : null}
      {active ? <div className="flex flex-wrap items-center gap-3"><Badge tone={STATUS[active]!.tone}>{STATUS[active]!.label}</Badge>
        <Link className="text-sm font-bold text-navy underline" href="/finance?tab=rewards">عرض كل المكافآت</Link></div> : null}
      {shown.length ? (
        <ul className="divide-y divide-line rounded-xl border border-line text-sm">
          {shown.map((r) => {
            const st = STATUS[r.status]!;
            const t = box[r.id] ?? boxes(r.currency)[0]?.id ?? '';
            return (
              <li key={r.id} className="flex flex-wrap items-center gap-3 px-3 py-2">
                <span className="flex-1"><b className="text-navy">{r.student}</b> · {r.center} · {r.reason} · <span dir="ltr">{r.amount} {r.currency}</span></span>
                <Badge tone={st.tone}>{st.label}</Badge>
                {r.status === 'proposed' && data.can_decide ? (
                  <>
                    <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('decide_reward', { p_reward: r.id, p_approve: true }))}>موافقة</button>
                    <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => run(() => rpc('decide_reward', { p_reward: r.id, p_approve: false }))}>رفض</button>
                  </>
                ) : null}
                {r.status === 'approved' && data.can_pay ? (
                  <>
                    <select aria-label="الخزينة" value={t} onChange={(e) => setBox({ ...box, [r.id]: e.target.value })} className={`${inputCls} w-48`}>
                      {boxes(r.currency).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
                    </select>
                    <button type="button" className={btnPrimary} disabled={busy || !ready || !t} onClick={() => run(() => rpc('pay_reward', { p_reward: r.id, p_treasury: t }), { success: 'صُرفت المكافأة' })}>صرف</button>
                  </>
                ) : null}
              </li>
            );
          })}
        </ul>
      ) : <Empty>لا توجد مكافآت للعرض.</Empty>}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export function Advances({ data, accounts }: { data: RA; accounts: Account[] }) {
  const { busy, error, done, ready, run } = useAction();
  const boxes = accounts.filter((a) => a.can_disburse && (a.subtype === 'treasury' || a.subtype === 'bank'));
  const [user, setUser] = useState('');
  const [amount, setAmount] = useState('');
  const [inst, setInst] = useState('1');
  const [box, setBox] = useState(boxes[0]?.id ?? '');
  return (
    <div className="space-y-4">
      <FinanceLaunch label="صرف سلفة" icon="wallet" description="اختر الموظف والخزينة وحدد عدد الأقساط.">
      <div className="grid gap-3 sm:grid-cols-2">
        <Field label="الموظف" htmlFor="ad-u">
          <select id="ad-u" value={user} onChange={(e) => setUser(e.target.value)} className={inputCls}>
            <option value="">اختر</option>
            {data.staff.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
        </Field>
        <Field label="المبلغ" htmlFor="ad-a">
          <input id="ad-a" dir="ltr" inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} className={inputCls} />
        </Field>
        <Field label="عدد الأقساط" htmlFor="ad-i">
          <input id="ad-i" dir="ltr" type="number" min={1} max={60} value={inst} onChange={(e) => setInst(e.target.value)} className={inputCls} />
        </Field>
        <Field label="الخزينة" htmlFor="ad-t">
          <select id="ad-t" value={box} onChange={(e) => setBox(e.target.value)} className={inputCls}>
            {boxes.map((a) => <option key={a.id} value={a.id}>{a.name} ({a.currency})</option>)}
          </select>
        </Field>
        <div className="self-end">
          <button type="button" className={btnPrimary} disabled={busy || !ready || !user || !box || !(Number(amount) > 0)}
            onClick={() => run(() => rpc('give_advance', { p_user: user, p_amount: Number(amount), p_installments: Number(inst), p_treasury: box }), { success: 'صُرفت السلفة', onOk: () => setAmount('') })}>
            صرف سلفة
          </button>
        </div>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
      </FinanceLaunch>
      {data.advances.length ? (
        <ul className="divide-y divide-line rounded-xl border border-line text-sm">
          {data.advances.map((a) => (
            <li key={a.id} className="px-3 py-2">
              <b className="text-navy">{a.name}</b> · <span dir="ltr">{a.amount} {a.currency}</span> · {a.installments} قسط · {a.status === 'cancelled' ? 'ملغاة' : <>المتبقي <span dir="ltr">{a.remaining}</span></>}
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}
