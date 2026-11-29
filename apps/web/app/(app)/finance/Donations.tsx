'use client';

import { PdfDownload } from '@/components/PdfDownload';
import { AcademyIcon } from '@/components/AcademyIcon';
import { FinanceLaunch } from './FinanceDialog';
import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, Empty, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import type { Account } from './FinanceForms';

export interface Donation { id: string; receipt_no: string; donor: string | null; kind: string; amount: number | null; currency: string; description: string | null; estimated_value: number | null; purpose: string | null; date: string }

/** التبرعات: نقدي يدخل الخزينة، وعيني بوصف وقيمة تقديرية، ولكل تبرع إيصال */
export function Donations({ donations, accounts, canRecord, openRecord }: { donations: Donation[]; accounts: Account[]; canRecord: boolean; openRecord: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  const treasuries = accounts.filter((a) => a.subtype === 'treasury' || a.subtype === 'bank');
  const [kind, setKind] = useState<'cash' | 'in_kind'>('cash');
  const [anon, setAnon] = useState(false);
  const [donor, setDonor] = useState('');
  const [phone, setPhone] = useState('');
  const [treasury, setTreasury] = useState(treasuries[0]?.id ?? '');
  const [amount, setAmount] = useState('');
  const [desc, setDesc] = useState('');
  const [est, setEst] = useState('');
  const [purpose, setPurpose] = useState('');
  // مفتاح العملية: إعادة الإرسال نفسها لا تسجّل تبرعاً ثانياً، ويتجدد بعد كل تسجيل ناجح
  const [op, setOp] = useState(() => crypto.randomUUID());
  const t = treasuries.find((a) => a.id === treasury);
  const valid = (anon || donor.trim().length >= 2) && t && (kind === 'cash' ? Number(amount) > 0 : desc.trim().length >= 2);

  return (
    <div className="space-y-4">
      {canRecord ? (
        <FinanceLaunch label="تسجيل تبرع" icon="award" initiallyOpen={openRecord} description="اختر نوع التبرع لإظهار الحقول المناسبة.">
          <div className="flex flex-wrap gap-2">
            <button type="button" className={kind === 'cash' ? btnPrimary : btnGhost} onClick={() => setKind('cash')}>تبرع نقدي</button>
            <button type="button" className={kind === 'in_kind' ? btnPrimary : btnGhost} onClick={() => setKind('in_kind')}>تبرع عيني</button>
          </div>
          <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            <Field label="اسم المتبرع" htmlFor="dn-n">
              <input id="dn-n" value={donor} disabled={anon} maxLength={160} onChange={(e) => setDonor(e.target.value)} className={inputCls} />
            </Field>
            <Field label="الجوال" htmlFor="dn-p">
              <input id="dn-p" dir="ltr" value={phone} maxLength={30} onChange={(e) => setPhone(e.target.value)} className={inputCls} />
            </Field>
            <label className="flex items-center gap-2 self-end text-sm font-bold">
              <input type="checkbox" checked={anon} onChange={() => setAnon(!anon)} /> فاعل خير
            </label>
            <Field label={kind === 'cash' ? 'الخزينة' : 'العملة (حسب الخزينة)'} htmlFor="dn-t">
              <select id="dn-t" value={treasury} onChange={(e) => setTreasury(e.target.value)} className={inputCls}>
                {treasuries.map((a) => <option key={a.id} value={a.id}>{a.name} ({a.currency})</option>)}
              </select>
            </Field>
            {kind === 'cash' ? (
              <Field label="المبلغ" htmlFor="dn-a">
                <input id="dn-a" dir="ltr" inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} className={inputCls} />
              </Field>
            ) : (
              <>
                <Field label="وصف التبرع" htmlFor="dn-d">
                  <input id="dn-d" value={desc} maxLength={500} onChange={(e) => setDesc(e.target.value)} className={inputCls} />
                </Field>
                <Field label="القيمة التقديرية" htmlFor="dn-e">
                  <input id="dn-e" dir="ltr" inputMode="decimal" value={est} onChange={(e) => setEst(e.target.value)} className={inputCls} />
                </Field>
              </>
            )}
            <Field label="الغرض" htmlFor="dn-u">
              <input id="dn-u" value={purpose} maxLength={300} onChange={(e) => setPurpose(e.target.value)} className={inputCls} />
            </Field>
          </div>
          <button
            type="button"
            className={btnPrimary}
            disabled={busy || !ready || !valid}
            onClick={() =>
              run(
                () =>
                  rpc('record_donation', {
                    p_kind: kind, p_donor: donor, p_phone: phone, p_anonymous: anon, p_amount: kind === 'cash' ? Number(amount) : null, p_currency: t!.currency,
                    p_treasury: kind === 'cash' ? treasury : null, p_description: desc, p_estimated: est ? Number(est) : null, p_purpose: purpose, p_date: null, p_client_op_id: op,
                  }),
                { success: 'سُجّل التبرع', onOk: () => { setOp(crypto.randomUUID()); setDonor(''); setPhone(''); setAmount(''); setDesc(''); setEst(''); setPurpose(''); } },
              )
            }
          >
            تسجيل التبرع
          </button>
        </FinanceLaunch>
      ) : null}
      <dl className="finance-panel grid grid-cols-3 divide-x divide-x-reverse divide-line text-center">
        {[
          ['التبرعات المسجلة', donations.length],
          ['تبرعات نقدية', donations.filter((donation) => donation.kind === 'cash').length],
          ['تبرعات عينية', donations.filter((donation) => donation.kind === 'in_kind').length],
        ].map(([label, count]) => <div key={label} className="px-1">
          <dt className="text-xs text-ink-muted">{label}</dt>
          <dd className="text-xl font-extrabold text-navy">{count}</dd>
        </div>)}
      </dl>
      <section className="finance-panel" aria-labelledby="finance-donations">
        <div className="finance-section-heading"><div>
          <h2 id="finance-donations">سجل التبرعات والإيصالات</h2>
          <p>التبرعات المسجلة وإيصالاتها المرقّمة.</p>
        </div></div>
        {donations.length ? (
          <ul className="divide-y divide-line text-sm">
            {donations.map((d) => (
              <li key={d.id} className="flex flex-wrap items-center gap-3 py-3">
                <span className="finance-treasury-icon"><AcademyIcon name={d.kind === 'cash' ? 'money' : 'award'} size={18} /></span>
                <div className="min-w-32 flex-1">
                  <span className="block font-extrabold text-navy">{d.donor ?? 'فاعل خير'}</span>
                  <span className="text-xs text-ink-muted">{d.date}</span>
                </div>
                <Badge tone={d.kind === 'cash' ? 'green' : 'navy'}>{d.kind === 'cash' ? 'نقدي' : 'عيني'}</Badge>
                <span className="font-bold text-navy">{d.kind === 'cash' ? <bdi dir="ltr">{d.amount} {d.currency}</bdi> : d.description}</span>
                <a href={`/donation-print/${d.id}`} target="_blank" rel="noreferrer" className="text-xs font-bold text-gold-700 hover:underline">
                  الإيصال {d.receipt_no}
                </a>
                <PdfDownload path={`/donation-print/${d.id}`} label="تنزيل" className="text-xs font-bold text-navy hover:underline disabled:opacity-60" />
              </li>
            ))}
          </ul>
        ) : <Empty>لا توجد تبرعات مسجلة.</Empty>}
        {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
      </section>
    </div>
  );
}
