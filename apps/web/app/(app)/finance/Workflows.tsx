'use client';

import Link from 'next/link';
import { PdfDownload } from '@/components/PdfDownload';
import { useRef, useState, type FormEvent, type ReactNode } from 'react';
import { DataTable, cell } from '@/components/ListKit';
import { Section } from '@/components/PageKit';
import { Badge, Card, Empty, Field, Notice, btnDanger, btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { rpc, type Result } from '@/lib/client-api';
import {
  COLLECTION_METHODS, FINANCE_CURRENCIES, FINANCE_SOURCE_LABELS, FINANCE_STATUS, financeAmount, financeMoney, financeTotals, sumFinanceAmounts,
  type AcademyReversalRecord, type AcademyTransferData, type Allocation, type AllocationPlan, type ExpenseOwner, type FinanceCenter, type FinanceData, type FinanceMethod, type Receipt, type RevenueOwner, type TransferTerms, type Voucher, type VoucherMetadata,
} from '@/lib/finance-workflows';
import { useAction } from '@/lib/use-action';
import { FinanceAttachment } from './FinanceAttachment';
import { FinanceLaunch, FinanceScopeOptions } from './FinanceDialog';

const methods = Object.entries(COLLECTION_METHODS);
const optionCurrency = FINANCE_CURRENCIES.map((currency) => <option key={currency}>{currency}</option>);
const stamp = (value: string) => value.replace('T', ' ').slice(0, 16);

export function FinanceFilters({ tab, data, values }: {
  tab: string; data: FinanceData; values: Record<string, string | undefined>;
}) {
  const statuses = tab === 'revenue' ? ['missing', 'fixed'] : tab === 'expenses'
    ? ['pending', 'approved', 'awaiting_invoice', 'paid', 'rejected'] : ['draft', 'submitted', 'approved'];
  const hasFilters = Boolean(values.center || values.from || values.to || values.currency || values.status);
  const statusHref = (status: string) => {
    const params = new URLSearchParams({ tab });
    for (const key of ['center', 'from', 'to', 'currency'] as const) {
      if (values[key]) params.set(key, values[key]!);
    }
    if (status) params.set('status', status);
    return `/finance?${params}`;
  };

  return (
    <div className="space-y-2 rounded-2xl border border-line bg-white p-3 shadow-card">
      <nav aria-label="التصفية حسب الحالة" className="flex flex-wrap gap-1">
        {['', ...statuses].map((status) => {
          const active = (values.status ?? '') === status;
          const label = !status ? 'الكل' : tab === 'payroll' && status === 'approved' ? 'معتمد' : FINANCE_STATUS[status];
          return <Link key={status} href={statusHref(status)} aria-current={active ? 'true' : undefined}
            className={`inline-flex min-h-11 items-center rounded-lg px-3 text-sm font-bold ${active ? 'bg-navy text-white' : 'text-navy hover:bg-paper'}`}>{label}</Link>;
        })}
      </nav>
      <details className="border-t border-line px-2">
        <summary className="min-h-11 cursor-pointer py-2.5 text-sm font-bold text-navy">
          {hasFilters ? 'تعديل التصفية الحالية' : 'تصفية حسب الجهة والتاريخ والعملة'}
        </summary>
        <form action="/finance" className="grid items-end gap-3 pb-2 sm:grid-cols-2 lg:grid-cols-3">
          <input type="hidden" name="tab" value={tab} />
          <Field label={tab === 'payroll' ? 'المركز' : 'الجهة'} htmlFor="fin-center">
            <select id="fin-center" name="center" defaultValue={values.center} className={inputCls}>
              <option value="">{tab === 'payroll' ? 'جميع المراكز' : 'جميع الجهات'}</option>
              {tab !== 'payroll' && data.academy ? <option value="academy">الأكاديمية</option> : null}
              {data.centers.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>
          <Field label="من تاريخ" htmlFor="fin-from"><input id="fin-from" type="date" name="from" defaultValue={values.from} className={inputCls} /></Field>
          <Field label="إلى تاريخ" htmlFor="fin-to"><input id="fin-to" type="date" name="to" defaultValue={values.to} className={inputCls} /></Field>
          <Field label="العملة" htmlFor="fin-currency">
            <select id="fin-currency" name="currency" defaultValue={values.currency} className={inputCls}>
              <option value="">جميع العملات</option>{optionCurrency}
            </select>
          </Field>
          <input type="hidden" name="status" value={values.status ?? ''} />
          <div className="flex flex-wrap gap-2">
            <button className={btnPrimary}>تطبيق التصفية</button>
            {hasFilters ? <Link href={`/finance?tab=${tab}`} className={btnGhost}>مسح التصفية</Link> : null}
          </div>
        </form>
      </details>
    </div>
  );
}

export function FinanceStatus({ status }: { status: string }) {
  return <Badge tone={status === 'paid' || status === 'fixed' ? 'green' : status === 'rejected' ? 'red' : status === 'approved' ? 'navy' : 'gold'}>
    {FINANCE_STATUS[status] ?? status}
  </Badge>;
}

interface RateQuote { id: string; date: string; rates: Record<string, string> }

async function rateQuote(date: string, center: string): Promise<Result<RateQuote>> {
  const params = new URLSearchParams({ date, center });
  try {
    const result = await fetch(`/api/v1/finance/fx?${params}`);
    const data = await result.json();
    if (result.ok) return { ok: true, data };
    return { ok: false, code: 'rate', message: data.message };
  } catch {
    return { ok: false, code: 'rate', message: 'تعذّر الاتصال للحصول على أسعار الصرف' };
  }
}

function RatePreview({ date, rates, currency }: { date: string; rates: Record<string, string>; currency?: string }) {
  return (
    <div className="rounded-lg border border-line bg-navy-50 px-3 py-2 text-sm">
      <p className="font-bold text-navy">أسعار الصرف بتاريخ {date}</p>
      <p className="text-xs text-ink-muted">قيمة دولار أمريكي واحد بكل عملة</p>
      <ul className="mt-2 flex flex-wrap gap-2">
        {FINANCE_CURRENCIES.filter((code) => code !== 'USD' && rates[code]).map((code) => (
          <li key={code} className={`rounded-md px-2 py-1 ${code === currency ? 'bg-gold-soft font-bold text-gold-700' : 'bg-white text-navy'}`}>
            <bdi dir="ltr">1 USD = {financeAmount(String(rates[code]))} {code}</bdi>
          </li>
        ))}
      </ul>
    </div>
  );
}

function ManualFields() {
  return (
    <div className="grid gap-3 rounded-xl bg-navy-50 p-4 sm:grid-cols-2 lg:grid-cols-3">
      <p className="col-span-full text-sm font-bold text-navy">وحدات كل عملة مقابل دولار أمريكي واحد</p>
      {FINANCE_CURRENCIES.filter((c) => c !== 'USD').map((c) => (
        <label key={c} className="text-sm font-bold">{c}<input className={inputCls} dir="ltr" name={c} type="number" min="0.000000000001" step="any" required /></label>
      ))}
      <label className="text-sm font-bold">مصدر السعر<input name="source" className={inputCls} minLength={2} maxLength={200} required /></label>
      <label className="text-sm font-bold">سبب الإدخال اليدوي<input name="reason" className={inputCls} minLength={3} maxLength={500} required /></label>
    </div>
  );
}

function manualRates(form: FormData) {
  return {
    p_rates: Object.fromEntries(FINANCE_CURRENCIES.map((c) => [c, c === 'USD' ? '1' : String(form.get(c))])),
    p_source: String(form.get('source')), p_reason: String(form.get('reason')),
  };
}

function ReceiptForm({ centers, accounts, opening = false, academy = false }: {
  centers: RevenueOwner[]; accounts: FinanceData['accounts']; opening?: boolean; academy?: boolean;
}) {
  const action = useAction();
  const [center, setCenter] = useState(centers[0]?.id ?? '');
  const scope = centers.find((c) => c.id === center);
  const [currency, setCurrency] = useState('ILS');
  const [openingMode, setOpeningMode] = useState('');
  const [date, setDate] = useState(scope?.today ?? '');
  const [manual, setManual] = useState(false);
  const [canSavePending, setCanSavePending] = useState(false);
  const [quote, setQuote] = useState<RateQuote | null>(null);
  const operation = useRef<string | null>(null);
  const prefix = `${academy ? 'academy-' : ''}${opening ? 'opening' : 'in'}`;
  const title = opening ? 'الرصيد الافتتاحي' : academy ? 'إيراد الأكاديمية' : 'التوريد';
  const ownerLabel = academy ? 'الأكاديمية' : 'المركز';
  const ownerId = academy ? null : center;
  const availableAccounts = accounts.filter((a) => a.currency === currency && a.center_id === ownerId);

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const pending = (event.nativeEvent as SubmitEvent).submitter?.getAttribute('value') === 'pending';
    if (!manual && !pending && !quote) {
      void action.run(async () => {
        const result = await rateQuote(date, center);
        setCanSavePending(!result.ok);
        return result;
      }, { refresh: false, onOk: setQuote });
      return;
    }
    const args = {
      p_center: ownerId, p_on: date, p_currency: currency, p_amount: String(form.get('amount')),
      p_account: form.get('account') || null, p_operation: operation.current ??= crypto.randomUUID(),
      ...(opening ? { p_mode: openingMode, p_reference: form.get('reference') } : { p_method: form.get('method') }),
    };
    const command = opening ? 'record_finance_opening' : 'record_finance_receipt';
    const element = event.currentTarget;
    void action.run(async () => {
      if (manual) return rpc(command, { ...args, ...manualRates(form) });
      if (pending) return rpc(command, args);
      return rpc(command, { ...args, p_quote: quote?.id });
    }, { success: pending ? `حُفظ ${title} بانتظار سعر الصرف` : `حُفظ ${title} وثُبّت سعر الصرف`,
      onOk: () => { operation.current = null; setManual(false); setQuote(null); setCanSavePending(false); if (opening) { element.reset(); setOpeningMode(''); } } });
  }

  return (
    <Card title={opening ? (academy ? 'رصيد افتتاحي لخزينة الأكاديمية' : 'رصيد افتتاحي لخزينة مركز') : academy ? 'تسجيل إيراد للأكاديمية' : 'تسجيل إيراد لمركز'}>
      <form onSubmit={submit} className="space-y-4">
        <fieldset disabled={action.busy} className="grid min-w-0 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {!academy ? <Field label="المركز" htmlFor={`${prefix}-center`}><select id={`${prefix}-center`} value={center} className={inputCls} onChange={(e) => {
            setCenter(e.target.value); setDate(centers.find((c) => c.id === e.target.value)?.today ?? '');
            setManual(false); setQuote(null); setCanSavePending(false);
          }}>{centers.map((c) => <option value={c.id} key={c.id}>{c.name}</option>)}</select></Field> : null}
          <Field label={opening ? 'تاريخ الرصيد الافتتاحي' : 'تاريخ التوريد'} htmlFor={`${prefix}-date`}><input id={`${prefix}-date`} type="date" value={date} max={scope?.today} required className={inputCls}
            onChange={(e) => { setDate(e.target.value); setQuote(null); setCanSavePending(false); }} /></Field>
          <Field label="المبلغ" htmlFor={`${prefix}-amount`}><input id={`${prefix}-amount`} name="amount" type="number" min="0.01" step="0.01" dir="ltr" required className={inputCls} /></Field>
          <Field label="العملة" htmlFor={`${prefix}-cur`}><select id={`${prefix}-cur`} value={currency} onChange={(e) => setCurrency(e.target.value)} className={inputCls}>{optionCurrency}</select></Field>
          {!opening ? <Field label="طريقة التحصيل" htmlFor={`${prefix}-method`}><select id={`${prefix}-method`} name="method" className={inputCls}>
            {methods.map(([key, label]) => <option value={key} key={key}>{label}</option>)}
          </select></Field> : null}
          <Field label="الصندوق أو الحساب" htmlFor={`${prefix}-account`}><select key={center + currency}
            id={`${prefix}-account`} name="account" required={opening} className={inputCls}>
            <option value="">{opening ? 'اختر صندوقًا أو حسابًا' : academy ? 'الخزينة الافتراضية للأكاديمية' : 'الخزينة الافتراضية للمركز'}</option>
            {availableAccounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select></Field>
          {opening ? <>
            <Field label="حالة الرصيد في الدفاتر" htmlFor={`${prefix}-mode`}>
              <select id={`${prefix}-mode`} required value={openingMode} onChange={(e) => setOpeningMode(e.target.value)} className={inputCls}>
                <option value="">اختر حالة الرصيد</option>
                <option value="existing">رصيد مقيّد في الصندوق بالفعل</option>
                <option value="equity">رصيد يحتاج قيدًا افتتاحيًا</option>
              </select>
            </Field>
            <Field label="مرجع الرصيد الافتتاحي" htmlFor={`${prefix}-reference`}>
              <input id={`${prefix}-reference`} name="reference" className={inputCls} minLength={3} maxLength={500}
                placeholder="رقم محضر الجرد أو كشف الحساب" required />
            </Field>
            <p className="col-span-full text-sm text-ink-muted">{openingMode === 'existing'
              ? 'يُتاح للصرف من الجزء المتاح في الدفاتر دون إنشاء قيد إضافي.'
              : openingMode === 'equity' ? 'يُثبت بقيد في حساب حقوق الملكية والأرصدة الافتتاحية.'
              : 'حدّد هل سبق تسجيل المبلغ في رصيد الصندوق.'}</p>
            {!availableAccounts.length ? <div className="col-span-full">
              <button type="button" className={btnGhost} disabled={!action.ready || action.busy}
                onClick={() => action.run(() => rpc('create_finance_cashbox', { p_center: ownerId, p_currency: currency }), { success: `أُعدّت خزينة ${ownerLabel}` })}>
                إعداد خزينة {ownerLabel} بهذه العملة
              </button>
            </div> : null}
          </> : null}
        </fieldset>
        {manual ? <ManualFields /> : quote ? <RatePreview {...quote} currency={currency} /> : null}
        <div className="flex flex-wrap gap-2">
          <button className={btnPrimary} disabled={!action.ready || action.busy}>{manual ? 'حفظ بالسعر اليدوي' : quote ? `تأكيد حفظ ${title}` : 'جلب ومعاينة أسعار الصرف'}</button>
          {canSavePending && !manual ? <button value="pending" className={btnGhost} disabled={action.busy}>حفظ بانتظار السعر</button> : null}
          {scope?.can_manual ? <button type="button" className={btnGhost} onClick={() => { setManual(!manual); setQuote(null); setCanSavePending(false); }} disabled={action.busy}>{manual ? 'استخدام المصدر التلقائي' : 'إدخال السعر يدوياً'}</button> : null}
        </div>
        {action.error ? <Notice kind="error">{action.error}</Notice> : action.done ? <Notice kind="success">{action.done}</Notice> : null}
      </form>
    </Card>
  );
}

function CompleteReceipt({ receipt, allowManual }: { receipt: Pick<Receipt, 'id' | 'received_on' | 'center_id'>; allowManual: boolean }) {
  const action = useAction();
  const [manual, setManual] = useState(false);
  const [quote, setQuote] = useState<RateQuote | null>(null);
  const args = { p_center: receipt.center_id, p_id: receipt.id };
  return (
    <form className="space-y-2" onSubmit={(event) => {
      event.preventDefault();
      const form = new FormData(event.currentTarget);
      if (!manual && !quote) {
        void action.run(() => rateQuote(receipt.received_on, receipt.center_id ?? 'academy'), { refresh: false, onOk: setQuote });
        return;
      }
      void action.run(async () => {
        if (manual) return rpc('record_finance_receipt', { ...args, ...manualRates(form) });
        return rpc('record_finance_receipt', { ...args, p_quote: quote?.id });
      });
    }}>
      {manual ? <ManualFields /> : quote ? <RatePreview {...quote} /> : null}
      <div className="flex flex-wrap gap-2">
        <button className={btnGhost} disabled={!action.ready || action.busy}>{manual || quote ? 'تأكيد تثبيت السعر' : 'جلب ومعاينة أسعار الصرف'}</button>
        {allowManual ? <button type="button" className={btnGhost} disabled={action.busy} onClick={() => { setManual(!manual); setQuote(null); }}>{manual ? 'رجوع' : 'إدخال يدوي'}</button> : null}
      </div>
      {action.error ? <Notice kind="error">{action.error}</Notice> : null}
    </form>
  );
}

export function RevenueWorkflows({ data, filter, openRecord }: { data: FinanceData; filter: ReactNode; openRecord: boolean }) {
  const recorders = data.centers.filter((c) => c.can_record);
  return (
    <div className="space-y-5">
      {data.academy?.can_record || recorders.length ? (
        <FinanceLaunch label="تسجيل إيراد" icon="money" description="سجّل توريد المال إلى خزينة الأكاديمية أو المركز." initiallyOpen={openRecord}>
          <FinanceScopeOptions
            academy={data.academy?.can_record ? <ReceiptForm centers={[data.academy]} accounts={data.accounts} academy /> : null}
            center={recorders.length ? <ReceiptForm centers={recorders} accounts={data.accounts} /> : null} />
        </FinanceLaunch>
      ) : null}
      {filter}
      {data.academy_cashboxes ? <Section title="خزينة الأكاديمية">
        {data.academy_cashboxes.length ? <DataTable head={['الصندوق أو الحساب', 'العملة', 'الرصيد']}>
          {data.academy_cashboxes.map((a) => <tr key={a.id}>
            <td className={cell}>{a.name}</td><td className={cell}>{a.currency}</td><td className={cell}>{financeAmount(a.amount)}</td>
          </tr>)}
        </DataTable> : <Empty>لا توجد صناديق أو حسابات بهذه العملة.</Empty>}
      </Section> : null}
      {data.academy?.can_record ? <>
        <details className="space-y-3">
          <summary className="cursor-pointer text-sm font-bold text-navy">رصيد افتتاحي لخزينة الأكاديمية</summary>
          <p className="text-sm text-ink-muted">استخدمه عندما يكون الرصيد في صندوق تتبعه الأكاديمية مباشرة.</p>
          <ReceiptForm centers={[data.academy]} accounts={data.accounts} academy opening />
        </details>
      </> : null}
      {recorders.length > 0 ? <>
        <details className="space-y-3">
          <summary className="cursor-pointer text-sm font-bold text-navy">رصيد افتتاحي لخزينة مركز</summary>
          <p className="text-sm text-ink-muted">اختر المركز الذي يتبعه الصندوق ثم حدّد رصيده الافتتاحي.</p>
          <ReceiptForm centers={recorders} accounts={data.accounts} opening />
        </details>
      </> : null}
      <div id="finance-available" className="scroll-mt-24"><Section title="الأرصدة المتاحة">
        {data.balances.length ? <DataTable head={['الجهة', 'مصدر الرصيد', 'العملة', 'المتاح', 'الدفعات']}>
          {data.balances.map((b) => <tr key={b.lots[0]?.id}>
            <td className={cell}>{b.center}</td>
            <td className={cell}>{b.account} · {FINANCE_SOURCE_LABELS[b.method]}</td>
            <td className={cell}>{b.currency}</td>
            <td className={cell}>{financeAmount(b.amount)}</td>
            <td className={cell}><details><summary className="cursor-pointer">{b.lots.length} دفعة</summary><ul>
              {b.lots.map((lot) => <li key={lot.id}>
                <a className="font-bold text-navy underline" href={b.method === 'transfer'
                  ? `/finance?tab=transfers#transfer-${lot.id}`
                  : `/finance?tab=revenue&center=${b.center_id ?? 'academy'}&from=${lot.date}&to=${lot.date}#receipt-${lot.id}`}>
                  {b.method === 'transfer' ? 'دفعة تحويل' : b.method === 'opening' ? 'رصيد افتتاحي' : b.center_id === null ? 'إيراد الأكاديمية' : 'توريد'} {lot.number}
                </a> · {financeAmount(lot.amount)} {b.currency}
              </li>)}
            </ul></details></td>
          </tr>)}
        </DataTable> : <Empty>لا توجد أرصدة متاحة.</Empty>}
      </Section>
      </div>
      <Section title="الإيرادات والأرصدة الافتتاحية">
        {data.receipts.length ? <DataTable head={['رقم الدفعة وتاريخها', 'الجهة والمصدر', 'المبلغ والمتبقي', 'سعر يوم الدفعة', 'العكس']}>
          {data.receipts.map((r) => {
            const scope = r.center_id === null ? data.academy : data.centers.find((c) => c.id === r.center_id);
            const metadata = data.receipt_reversal_metadata?.[r.id];
            return <tr key={r.id} id={`receipt-${r.id}`} className="target:bg-gold-soft">
              <td className={cell}><b>{r.method === 'opening' ? 'رصيد افتتاحي' : r.center_id === null ? 'إيراد الأكاديمية' : 'توريد'} {r.number}</b><br />{r.received_on}</td>
              <td className={cell}>{r.center}<br />{r.account} · {FINANCE_SOURCE_LABELS[r.method]}</td>
              <td className={cell}><b dir="ltr">{financeAmount(r.amount)} {r.currency}</b><br />المتبقي {financeAmount(r.remaining)}</td>
              <td className={cell}>{r.rates ? <details>
                <summary className="cursor-pointer">
                  {r.currency !== 'USD' && r.rates[r.currency] ? <bdi dir="ltr">1 USD = {financeAmount(String(r.rates[r.currency]))} {r.currency}</bdi> : 'عرض أسعار الصرف المثبّتة'}
                </summary>
                <p className="text-xs text-ink-muted">{r.rate_source}</p>
                <RatePreview date={r.received_on} rates={r.rates} currency={r.currency} />
                {r.rate_reason ? <p>{r.rate_reason} · {r.rate_user} · {r.rate_at && stamp(r.rate_at)}</p> : null}
              </details> : metadata?.reversal ? '—' : <div className="space-y-2">
                <FinanceStatus status="missing" />
                <p>يمكن استخدام الدفعة بعملتها الأصلية.</p>
                {scope?.can_record ? <CompleteReceipt receipt={r} allowManual={scope.can_manual} /> : null}
              </div>}</td>
              <td className={cell}>{metadata?.reversal ? <AcademyReversalDetails reversal={metadata.reversal} /> :
                metadata?.can_reverse ? metadata.used ? <span className="text-sm text-ink-muted">سبق استخدام الدفعة.</span> :
                  <ReverseAcademyOperation id={r.id} operation={r.method === 'opening' ? 'opening' : 'receipt'} /> : null}</td>
            </tr>;
          })}
        </DataTable> : <Empty>لا توجد دفعات ضمن نتائج التصفية.</Empty>}
      </Section>
    </div>
  );
}

function TransferPrice({ terms }: { terms: TransferTerms }) {
  return <div className="space-y-1 text-sm">
    <div className="font-bold" dir="ltr">{financeAmount(terms.source_amount)} {terms.source_currency} → {financeAmount(terms.destination_amount)} {terms.destination_currency}</div>
    <div><span dir="ltr">1 {terms.source_currency} = {financeAmount(terms.rate)} {terms.destination_currency}</span> · {terms.rate_source}</div>
  </div>;
}

function AcademyTransferForm({ data }: { data: AcademyTransferData }) {
  const action = useAction();
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [manual, setManual] = useState(false);
  const [preview, setPreview] = useState<{ terms: TransferTerms; args: Record<string, unknown>; operation: string } | null>(null);
  const source = data.accounts.find((a) => a.id === from);
  const destination = data.accounts.find((a) => a.id === to);
  const exchange = Boolean(source && destination && source.currency !== destination.currency);

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const element = event.currentTarget;
    const form = new FormData(element);
    if (preview) {
      void action.run(() => rpc('finance_academy_transfer', {
        ...preview.args, p_expected: preview.terms.destination_amount, p_operation: preview.operation,
      }), { success: 'سُجّل التحويل', onOk: () => { setPreview(null); element.reset(); setFrom(''); setTo(''); setManual(false); } });
      return;
    }
    const date = String(form.get('date'));
    const args: Record<string, unknown> = {
      p_from: from, p_to: to, p_on: date, p_amount: form.get('amount'), p_reference: form.get('reference'),
    };
    void action.run(async () => {
      if (exchange && manual) Object.assign(args, manualRates(form));
      else if (exchange) {
        const quote = await rateQuote(date, 'academy');
        if (!quote.ok) return quote;
        args.p_quote = quote.data.id;
      }
      return rpc<TransferTerms>('finance_academy_transfer', args);
    }, { refresh: false, onOk: (terms) => setPreview({ terms, args, operation: crypto.randomUUID() }) });
  }

  return <Card title="تحويل بين صناديق خزينة الأكاديمية">
    <form className="space-y-4" onSubmit={submit} onChange={() => setPreview(null)}>
      <fieldset disabled={action.busy} className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <Field label="الصندوق المصدر" htmlFor="transfer-from">
          <select id="transfer-from" required value={from} className={inputCls}
            onChange={(event) => { setFrom(event.target.value); if (event.target.value === to) setTo(''); }}>
            <option value="">اختر الصندوق</option>
            {data.accounts.map((a) => <option value={a.id} key={a.id}>{a.name} ({a.currency})</option>)}
          </select>
        </Field>
        <Field label="الصندوق المستلم" htmlFor="transfer-to">
          <select id="transfer-to" required value={to} className={inputCls} onChange={(event) => setTo(event.target.value)}>
            <option value="">اختر الصندوق</option>
            {data.accounts.filter((a) => a.id !== from).map((a) => <option value={a.id} key={a.id}>{a.name} ({a.currency})</option>)}
          </select>
        </Field>
        <Field label="تاريخ التحويل" htmlFor="transfer-date"><input id="transfer-date" name="date" type="date" required
          max={data.today} defaultValue={data.today} className={inputCls} /></Field>
        <Field label={source ? `المبلغ المخصوم (${source.currency})` : 'المبلغ المخصوم'} htmlFor="transfer-amount">
          <input id="transfer-amount" name="amount" type="number" min="0.01" step="0.01" dir="ltr" required className={inputCls} />
        </Field>
        <Field label="مرجع التحويل أو البيان" htmlFor="transfer-reference"><input id="transfer-reference" name="reference"
          minLength={3} maxLength={500} required className={inputCls} /></Field>
      </fieldset>
      {exchange && data.can_manual ? <button type="button" className={btnGhost} disabled={action.busy}
        onClick={() => { setManual(!manual); setPreview(null); }}>
        {manual ? 'استخدام المصدر التلقائي' : 'إدخال السعر يدويًا'}
      </button> : null}
      {exchange && manual ? <fieldset disabled={action.busy}><ManualFields /></fieldset> : null}
      {preview ? <div className="rounded-xl bg-navy-50 p-4"><TransferPrice terms={preview.terms} /></div> : null}
      <button className={btnPrimary} disabled={!action.ready || action.busy || !source || !destination}>
        {preview ? 'تأكيد التحويل' : 'معاينة التحويل'}
      </button>
      {action.error ? <Notice kind="error">{action.error}</Notice> : action.done ? <Notice kind="success">{action.done}</Notice> : null}
    </form>
  </Card>;
}

function AcademyReversalDetails({ reversal }: { reversal: AcademyReversalRecord }) {
  return <div className="space-y-1 text-sm">
    <Badge tone="gray">معكوس</Badge>
    <p>{reversal.date}{reversal.actor ? ` · ${reversal.actor}` : ''}</p>
    <p className="whitespace-pre-wrap">{reversal.reason}</p>
    {reversal.entries.length
      ? <p>القيود العكسية <span dir="ltr">{reversal.entries.map((entry) => `#${entry.number} ${entry.currency}`).join(' · ')}</span></p>
      : <p>حُرر تخصيص الرصيد.</p>}
  </div>;
}

const academyReversalActions = {
  receipt: { label: 'عكس الإيراد', command: 'reverse_finance_academy_receipt' },
  opening: { label: 'عكس الرصيد الافتتاحي', command: 'reverse_finance_academy_opening' },
  transfer: { label: 'عكس التحويل', command: 'reverse_finance_academy_transfer' },
};

function ReverseAcademyOperation({ id, operation }: { id: string; operation: keyof typeof academyReversalActions }) {
  const action = useAction();
  const { label, command } = academyReversalActions[operation];
  return <details className="space-y-2">
    <summary className="cursor-pointer text-sm font-bold text-bad-fg">{label}</summary>
    <form className="space-y-2" onSubmit={(event) => {
      event.preventDefault();
      const form = new FormData(event.currentTarget);
      void action.run(() => rpc(command, {
        p_id: id, p_reason: form.get('reason'),
      }));
    }}>
      <Field label="سبب العكس" htmlFor={`reverse-${operation}-${id}`}>
        <textarea id={`reverse-${operation}-${id}`} name="reason" rows={2} required minLength={3} maxLength={400} className={inputCls} />
      </Field>
      <button className={btnDanger} disabled={!action.ready || action.busy}>تأكيد {label}</button>
      {action.error ? <Notice kind="error">{action.error}</Notice> : null}
    </form>
  </details>;
}

export function AcademyTransfers({ data, openRecord }: { data: AcademyTransferData; openRecord: boolean }) {
  return <div className="space-y-5">
    {data.can_record ? data.accounts.length > 1 ? (
      <FinanceLaunch label="نقل بين صندوقين" icon="transfer" initiallyOpen={openRecord}>
        <AcademyTransferForm data={data} />
      </FinanceLaunch>
    ) :
      <Notice kind="info">يلزم صندوقان لإجراء التحويل. يمكنك إعداد صندوق بالعملة المطلوبة من <Link className="underline" href="/finance?tab=revenue&center=academy">إيرادات الأكاديمية</Link>.</Notice> : null}
    <Section title="سجل تحويلات خزينة الأكاديمية">
      {data.transfers.length ? <DataTable head={['التحويل', 'الصناديق', 'المبلغ والسعر المثبّت', 'المرجع', 'العكس']}>
        {data.transfers.map((t) => <tr key={t.id} id={`transfer-${t.receipt_id}`} className="target:bg-gold-soft">
          <td className={cell}><b>تحويل {t.number}</b><br />{t.date}</td>
          <td className={cell}>من {t.source}<br />إلى {t.destination}</td>
          <td className={cell}><TransferPrice terms={t} />
            {!t.reversal && !t.rates_fixed && data.can_record ? <details className="mt-2">
              <summary className="cursor-pointer">تثبيت سعر التحويل لأغراض الصرف بين العملات</summary>
              <CompleteReceipt receipt={{ id: t.receipt_id, center_id: null, received_on: t.date }} allowManual={data.can_manual} />
            </details> : null}
          </td>
          <td className={cell}>{t.reference}</td>
          <td className={cell}>{t.reversal ? <AcademyReversalDetails reversal={t.reversal} /> :
            data.can_reverse ? t.destination_intact ? <ReverseAcademyOperation id={t.id} operation="transfer" /> :
            <span className="text-sm text-ink-muted">استُخدمت الدفعة. اعكس العملية اللاحقة أولًا.</span> : null}</td>
        </tr>)}
      </DataTable> : <Empty>لا توجد تحويلات.</Empty>}
    </Section>
  </div>;
}

function ExpenseForm({ centers, academy = false }: { centers: FinanceCenter[]; academy?: boolean }) {
  const prefix = academy ? 'academy-expense' : 'ex';
  const action = useAction();
  const operation = useRef<string | null>(null);
  return <Card title={academy ? 'تسجيل مصروف للأكاديمية' : 'طلب مصروف لمركز'}>
    <form className="grid items-end gap-3 sm:grid-cols-2" onSubmit={(event) => {
      event.preventDefault();
      const form = event.currentTarget;
      const fields = new FormData(form);
      void action.run(() => rpc('save_finance_expense', {
        p_center: academy ? null : fields.get('center'), p_title: fields.get('title'), p_currency: fields.get('currency'),
        p_amount: fields.get('amount'), p_operation: operation.current ??= crypto.randomUUID(),
      }), { success: 'أُرسل المصروف للاعتماد', onOk: () => { operation.current = null; form.reset(); } });
    }}>
      {!academy ? <Field label="المركز" htmlFor="ex-center"><select id="ex-center" name="center" className={inputCls}>{centers.map((c) => <option value={c.id} key={c.id}>{c.name}</option>)}</select></Field> : null}
      <Field label="البيان" htmlFor={`${prefix}-title`}><input id={`${prefix}-title`} name="title" required minLength={2} maxLength={200} className={inputCls} /></Field>
      <Field label="المبلغ" htmlFor={`${prefix}-amount`}><input id={`${prefix}-amount`} name="amount" type="number" dir="ltr" min="0.01" step="0.01" required className={inputCls} /></Field>
      <Field label="عملة الصرف" htmlFor={`${prefix}-currency`}><select id={`${prefix}-currency`} name="currency" className={inputCls}>{optionCurrency}</select></Field>
      <button className={btnPrimary} disabled={!action.ready || action.busy}>إرسال للموافقة</button>
      <div className="col-span-full">{action.error ? <Notice kind="error">{action.error}</Notice> : action.done ? <Notice kind="success">{action.done}</Notice> : null}</div>
    </form>
  </Card>;
}

function AllocationRows({ rows, restored = false }: { rows: Allocation[]; restored?: boolean }) {
  return <DataTable head={['الدفعة ومصدر الرصيد', restored ? 'المبلغ المعاد' : 'الخصم', 'السعر المثبّت', 'المبلغ المغطّى', 'فرق التقريب']}>
    {rows.map((r) => <tr key={r.receipt_id + r.target}>
      <td className={cell}>{r.method === 'transfer' ? 'دفعة تحويل' : r.method === 'opening' ? 'رصيد افتتاحي' : 'توريد'} {r.number} · {r.account} · {FINANCE_SOURCE_LABELS[r.method]}<br />{r.rate_date}</td>
      <td className={cell}><span dir="ltr">{financeAmount(r.amount)} {r.currency}</span></td>
      <td className={cell}><span dir="ltr">1 {r.currency} = {financeAmount(r.rate)} {r.target}</span>{r.rate_source ? <div>{r.rate_source}</div> : null}</td>
      <td className={cell}><span dir="ltr">{financeAmount(r.covered)} {r.target}</span></td>
      <td className={cell}><span dir="ltr">{financeAmount(r.rounding)} {r.target}</span></td>
    </tr>)}
  </DataTable>;
}

function VoucherCoveragePreview({ plan, amounts }: { plan: AllocationPlan; amounts: Voucher['amounts'] }) {
  const covered = sumFinanceAmounts(plan.rows.map((row) => [row.target, row.covered]));
  const currencies = Object.keys(amounts);
  return (
    <section aria-label="تفصيل معاينة الصرف" className="space-y-3 rounded-xl border border-line bg-paper p-4 print:hidden">
      <div>
        <h4 className="font-extrabold text-navy">تفصيل معاينة الصرف</h4>
        <p className="text-sm text-ink-muted">{plan.funding_scope === 'academy' ? 'مصدر الصرف خزينة الأكاديمية' : 'مصدر الصرف خزينة المركز'}</p>
      </div>
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1 text-sm font-bold text-navy">
        <span>مبلغ السند</span>
        {currencies.map((currency) => <bdi dir="ltr" key={currency}>{financeMoney(amounts[currency]!, currency)}</bdi>)}
      </div>
      {plan.rows.length ? (
        <DataTable head={['الخزينة والدفعة', 'من رصيد الخزينة', 'سعر الصرف المستخدم', 'ما تغطّيه من السند']} minWidth="38rem">
          {plan.rows.map((row) => {
            const sameCurrency = row.currency === row.target;
            const originalRate = row.rates?.[row.currency];
            const targetRate = row.rates?.[row.target];
            return (
              <tr key={row.receipt_id + row.target}>
                <td className={cell}>
                  <strong className="text-navy">{row.account}</strong>
                  <p className="text-xs text-ink-muted">الدفعة رقم {row.number} · {FINANCE_SOURCE_LABELS[row.method]}</p>
                </td>
                <td className={cell}><bdi dir="ltr">{financeMoney(row.amount, row.currency)}</bdi></td>
                <td className={cell}>
                  {sameCurrency ? <span>العملة نفسها، 1 إلى 1</span> : <>
                    <bdi dir="ltr">1 {row.currency} ≈ {financeAmount(row.rate)} {row.target}</bdi>
                    {originalRate && targetRate ? <div className="text-xs text-ink-muted">
                      <bdi dir="ltr">1 USD = {financeAmount(String(originalRate))} {row.currency}</bdi>
                      <span aria-hidden="true"> · </span>
                      <bdi dir="ltr">1 USD = {financeAmount(String(targetRate))} {row.target}</bdi>
                    </div> : null}
                    <p className="text-xs text-ink-muted">سعر الدفعة · {row.rate_date}{row.rate_source ? ` · ${row.rate_source}` : ''}</p>
                  </>}
                </td>
                <td className={cell}>
                  <bdi dir="ltr" className="font-bold text-navy" title={financeAmount(row.covered)}>{financeMoney(row.covered, row.target)}</bdi>
                  {Number(row.rounding) > 0 ? <p className="text-xs text-ink-muted">فرق التقريب <bdi dir="ltr">{financeAmount(row.rounding)} {row.target}</bdi></p> : null}
                </td>
              </tr>
            );
          })}
        </DataTable>
      ) : <p className="text-sm text-ink-muted">لا توجد دفعات متاحة لتغطية السند.</p>}
      <dl className="grid gap-2 sm:grid-cols-2">
        <div className="rounded-lg border border-line bg-white p-3">
          <dt className="text-sm font-bold text-navy">إجمالي التغطية</dt>
          <dd className="mt-1 flex flex-wrap gap-x-3 text-sm font-extrabold text-navy">
            {currencies.map((currency) => <bdi dir="ltr" key={currency}>{financeMoney(covered[currency] ?? '0', currency)}</bdi>)}
          </dd>
        </div>
        <div className={`rounded-lg border p-3 ${plan.sufficient ? 'border-line bg-white text-navy' : 'border-bad-bd bg-bad-bg text-bad-fg'}`}>
          <dt className="text-sm font-bold">العجز</dt>
          <dd className="mt-1 flex flex-wrap gap-x-3 text-sm font-extrabold">
            {currencies.map((currency) => <bdi dir="ltr" key={currency}>{financeMoney(plan.shortfall[currency] ?? '0', currency)}</bdi>)}
          </dd>
        </div>
      </dl>
    </section>
  );
}

function VoucherCard({ voucher: v, scope, metadata }: { voucher: Voucher; scope?: ExpenseOwner | null; metadata?: VoucherMetadata }) {
  const action = useAction();
  const [plan, setPlan] = useState<AllocationPlan | null>(null);
  const [chosen, setChosen] = useState<FinanceMethod[]>([]);
  const preview = () => action.run(() => rpc<AllocationPlan>('pay_finance_voucher', { p_id: v.id }), {
    refresh: false, onOk: setPlan,
  });
  return <Card className="min-w-0">
    <div id={`voucher-${v.id}`} className="scroll-mt-24 space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3">
        <div>
          <p className="text-xs font-bold text-gold-700">سند صرف {v.number}</p>
          <h3 className="text-base font-extrabold text-navy">{v.title}</h3>
          <p className="flex flex-wrap gap-2 text-xs text-ink-muted">
            <span>{v.center}</span><bdi dir="ltr">{v.paid_on ?? v.created_at.slice(0, 10)}</bdi>
            {v.funded_by_academy ? <span>خزينة الأكاديمية</span> : null}
            {v.methods ? <span>{v.methods.map((m) => COLLECTION_METHODS[m]).join('، ')}</span> : null}
          </p>
        </div>
        <div className="flex items-center gap-3 sm:flex-col sm:items-end">
          <bdi dir="ltr" className="text-lg font-extrabold text-navy">{financeTotals(v.amounts)}</bdi>
          <FinanceStatus status={v.status} />
        </div>
      </div>
      <Link href={`/finance-voucher-print/${v.id}?center=${v.center_id ?? 'academy'}`} target="_blank" rel="noreferrer" className={btnGhost}>طباعة سند الصرف</Link>
      <details>
        <summary className="min-h-10 cursor-pointer py-2 text-sm font-bold text-navy">عرض تفاصيل السند</summary>
        <div className="flex flex-wrap gap-3 text-sm text-ink-muted">
        {v.creator ? <span>أعدّه {v.creator} · {stamp(v.created_at)}</span> : null}
        {v.approver && v.decided_at ? <span>القرار بواسطة {v.approver} · {stamp(v.decided_at)}</span> : null}
        {v.payer && v.paid_at ? <span>صرفه {v.payer} · {stamp(v.paid_at)}</span> : null}
        {v.buyer && v.finalized_at ? <span>أرفق الفاتورة {v.buyer} · {stamp(v.finalized_at)}</span> : null}
      </div>
      <div className="flex flex-wrap gap-3 text-sm font-bold text-navy">
        {v.request_id ? <Link className="underline" href={`/requests/${v.request_id}`}>الطلبية {v.request_number}</Link> : null}
        {v.files.map((file) => <a key={file.id} className="underline" href={`/api/v1/finance/voucher-files/${file.id}`}>{file.name}</a>)}
        {v.invoice_id ? <a className="underline" href={`/api/v1/request-attachments/${v.invoice_id}`}>فاتورة الشراء</a> : null}
        {v.payroll_id ? <>
          <Link className="underline" href={`/payroll-print?book=${v.payroll_id}`}>كتاب كشف الرواتب</Link>
          <PdfDownload path={`/payroll-print?book=${v.payroll_id}`} label="تنزيل الكتاب" />
        </> : null}
      </div>
      </details>
      {v.can_attach ? <details><summary className="cursor-pointer text-sm font-bold">إرفاق مستند</summary>
        <FinanceAttachment endpoint={`/api/v1/finance/vouchers/${v.id}/attachments`} label="مستند الصرف" />
      </details> : null}
      {v.status === 'pending' && scope?.can_decide ? <div className="flex gap-2">
        <button className={btnPrimary} disabled={!action.ready || action.busy} onClick={() => action.run(() => rpc('decide_finance_expense', { p_id: v.id, p_approve: true }))}>اعتماد</button>
        <button className={btnDanger} disabled={!action.ready || action.busy} onClick={() => action.run(() => rpc('decide_finance_expense', { p_id: v.id, p_approve: false }))}>رفض</button>
      </div> : null}
      {v.allocations?.length ? <details><summary className="cursor-pointer font-bold">مصادر الخصم</summary><AllocationRows rows={v.allocations} /></details> : null}
      {metadata?.can_reverse ? <details className="space-y-2">
        <summary className="cursor-pointer text-sm font-bold text-bad-fg">عكس الصرف</summary>
        <form className="space-y-3" onSubmit={(event) => {
          event.preventDefault();
          const form = new FormData(event.currentTarget);
          void action.run(() => rpc('reverse_finance_voucher', {
            p_id: v.id, p_attempt: metadata.payment_attempt, p_reason: form.get('reason'),
          }), { success: 'عُكس الصرف وأُعيدت المبالغ إلى مصادرها', onOk: () => setPlan(null) });
        }}>
          <p className="text-sm text-ink-muted">تعود المبالغ إلى دفعاتها وصناديقها ويعود السند إلى حالة معتمد وجاهز للصرف.</p>
          <Field label="سبب العكس" htmlFor={`reverse-${v.id}`}>
            <textarea id={`reverse-${v.id}`} name="reason" rows={2} required minLength={3} maxLength={400} className={inputCls} />
          </Field>
          <button className={btnDanger} disabled={!action.ready || action.busy}>تأكيد عكس الصرف</button>
        </form>
      </details> : null}
      {metadata?.reversals.length ? <details className="space-y-3">
        <summary className="cursor-pointer font-bold">سجل عكس الصرف</summary>
        {metadata.reversals.map((reversal) => <div key={reversal.id} className="space-y-2 rounded-xl border border-line p-3 text-sm">
          <p className="font-bold text-navy">{stamp(reversal.reversed_at)}{reversal.actor ? ` · ${reversal.actor}` : ''}</p>
          <p className="whitespace-pre-wrap">{reversal.reason}</p>
          {reversal.entries.length
      ? <p>القيود العكسية <span dir="ltr">{reversal.entries.map((entry) => `#${entry.number} ${entry.currency}`).join(' · ')}</span></p>
      : <p>حُرر تخصيص الرصيد.</p>}
          {reversal.invoice_id ? <a className="font-bold underline" href={`/api/v1/request-attachments/${reversal.invoice_id}`}>فاتورة الصرف الذي عُكس</a> : null}
          <AllocationRows rows={reversal.allocations} restored />
        </div>)}
      </details> : null}
      {v.status === 'approved' && scope?.can_pay ? <div className="space-y-3">
        <button className={btnGhost} disabled={!action.ready || action.busy} onClick={preview}>{plan ? 'تحديث توزيع الخصم' : 'معاينة توزيع الخصم'}</button>
        {plan ? <>
          <VoucherCoveragePreview plan={plan} amounts={v.amounts} />
          {plan.sufficient ? <>
            <fieldset className="flex flex-wrap gap-3">
              <legend className="mb-2 text-sm font-bold">طرق الصرف</legend>
              {methods.map(([key, label]) => <label key={key} className="flex items-center gap-1 text-sm">
                <input type="checkbox" checked={chosen.includes(key as FinanceMethod)} onChange={(e) => setChosen(e.target.checked
                  ? [...chosen, key as FinanceMethod] : chosen.filter((m) => m !== key))} />{label}
              </label>)}
            </fieldset>
            <button className={btnPrimary} disabled={action.busy || !chosen.length} onClick={() =>
              action.run(() => rpc('pay_finance_voucher', { p_id: v.id, p_plan: plan, p_methods: chosen }), {
                success: 'تم تنفيذ الصرف', onOk: () => setPlan(null),
              })}>تأكيد الصرف</button>
          </> : <Notice kind="error">
            <p>الرصيد المتاح في مصدر الصرف المحدد لا يغطي مبلغ السند.</p>
            <p className="mt-1 text-xs">تُستخدم الدفعات بعملة السند أولًا. وتحتاج الدفعات بالعملات الأخرى إلى سعر صرف مثبّت للدفعة.</p>
          </Notice>}
        </> : null}
      </div> : null}
      {action.error ? <Notice kind="error">{action.error}</Notice> : action.done ? <Notice kind="success">{action.done}</Notice> : null}
    </div>
  </Card>;
}

function CenterTreasurySettings({ centers }: { centers: FinanceCenter[] }) {
  const action = useAction();
  return <details className="space-y-3">
    <summary className="cursor-pointer text-sm font-bold text-navy">إعدادات الصرف من خزائن المراكز</summary>
    <DataTable head={['المركز', 'مصدر الصرف', 'الإجراء']}>
      {centers.map((center) => <tr key={center.id}>
        <td className={cell}>{center.name}</td>
        <td className={cell}>{center.treasury_enabled ? 'خزينة المركز' : 'خزينة الأكاديمية'}</td>
        <td className={cell}><button type="button" className={btnGhost} disabled={!action.ready || action.busy}
          onClick={() => action.run(() => rpc('set_finance_center_disbursement', {
            p_center: center.id, p_enabled: !center.treasury_enabled,
          }), { success: center.treasury_enabled ? 'أُوقف الصرف من خزينة المركز' : 'فُعّل الصرف من خزينة المركز' })}>
          {center.treasury_enabled ? 'إيقاف الصرف من المركز' : 'تفعيل الصرف من المركز'}
        </button></td>
      </tr>)}
    </DataTable>
    {action.error ? <Notice kind="error">{action.error}</Notice> : action.done ? <Notice kind="success">{action.done}</Notice> : null}
  </details>;
}

export function ExpenseWorkflows({ data, filter, openRequest }: { data: FinanceData; filter: ReactNode; openRequest: boolean }) {
  const action = useAction();
  const creators = data.centers.filter((c) => c.can_create);
  return <div className="space-y-5">
    {data.academy?.can_create || creators.length ? (
      <FinanceLaunch label="طلب مصروف" icon="plan" description="يُرسل الطلب للاعتماد قبل صرف المبلغ." initiallyOpen={openRequest}>
        <FinanceScopeOptions
          academy={data.academy?.can_create ? <ExpenseForm centers={[]} academy /> : null}
          center={creators.length ? <ExpenseForm centers={creators} /> : null} />
      </FinanceLaunch>
    ) : null}
    <ol aria-label="مراحل سند الصرف" className="grid grid-cols-3 divide-x divide-x-reverse divide-line rounded-xl border border-line bg-white text-center text-sm font-bold text-navy">
      {['الطلب', 'الاعتماد', 'الصرف'].map((step, i) => <li key={step} className="px-1 py-2 sm:p-3">
        <span aria-hidden="true" className="me-1 inline-grid h-6 w-6 place-items-center rounded-full bg-gold-soft text-gold-700">{i + 1}</span>{step}
      </li>)}
    </ol>
    {filter}
    {data.can_manage_center_treasuries && data.centers.length > 0 ? <CenterTreasurySettings centers={data.centers} /> : null}
    {data.requests.length > 0 ? <Section title="طلبيات معتمدة">
      <DataTable head={['الطلبية', 'المبلغ المعتمد', 'الإجراء']}>
        {data.requests.map((r) => <tr key={r.id}>
          <td className={cell}><Link href={`/requests/${r.id}`} className="font-bold underline">{r.number} · {r.title}</Link><br />{r.center}</td>
          <td className={cell}><span dir="ltr">{financeAmount(r.amount)} {r.currency}</span></td>
          <td className={cell}>{r.status === 'in_execution' ? <button className={btnGhost} disabled={!action.ready || action.busy}
            onClick={() => action.run(() => rpc('save_finance_expense', { p_request: r.id }))}>إنشاء سند</button>
            : <Link className="font-bold underline" href={`/requests/${r.id}`}>فتح الطلبية للتنفيذ</Link>}</td>
        </tr>)}
      </DataTable>
      {action.error ? <Notice kind="error">{action.error}</Notice> : null}
    </Section> : null}
    <Section title="سندات الصرف">
      <div className="space-y-4">
        {data.vouchers.length ? data.vouchers.map((v) => <VoucherCard key={v.id} voucher={v} scope={v.center_id === null ? data.academy : data.centers.find((c) => c.id === v.center_id)} metadata={data.voucher_metadata?.[v.id]} />)
          : <Empty>لا توجد سندات ضمن نتائج التصفية.</Empty>}
      </div>
    </Section>
  </div>;
}
