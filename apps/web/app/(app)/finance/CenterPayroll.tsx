'use client';

import { useState, type ReactNode } from 'react';
import Link from 'next/link';
import { DataTable, cell } from '@/components/ListKit';
import { Card, Empty, Field, Notice, btnGhost, btnPrimary, inputCls } from '@/components/ui';
import { FINANCE_CURRENCIES, financeAmount, financeTotals, type CenterPayroll as Book, type FinanceCenter, type FinanceData, type PayrollRow } from '@/lib/finance-workflows';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { FinanceStatus } from './Workflows';
import { FinanceLaunch } from './FinanceDialog';

function PayrollBook({ book, scope }: { book: Book; scope?: FinanceCenter }) {
  const action = useAction();
  const [rows, setRows] = useState(book.rows);
  const [dirty, setDirty] = useState(false);
  const editable = book.status === 'draft' && !!scope?.can_prepare;
  const disabled = !action.ready || action.busy;
  const update = (index: number, patch: Partial<PayrollRow>) => {
    setDirty(true);
    setRows((previous) => previous.map((r, i) => i === index ? { ...r, ...patch } : r));
  };
  function change(name: string) {
    const edits = name === 'save' ? Object.fromEntries(rows.map((r) => [r.line_id, {
      base: r.base, currency: r.currency, frequency: r.frequency, bonus: r.bonus || '0', deduction: r.deduction || '0', circle_id: r.circle_id,
    }])) : null;
    return action.run(() => rpc('finance_payroll_action', {
      p_center: book.center_id, p_period: book.period, p_action: name, p_version: book.version, p_edits: edits,
    }));
  }
  return <Card title={`${book.center_name} · ${book.period.slice(0, 7)}`}>
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <bdi dir="ltr" className="font-extrabold tabular-nums text-navy">{financeTotals(book.totals) || '—'}</bdi>
        {book.status === 'approved' ? <FinanceStatus status={book.voucher_status ?? 'approved'} /> : <FinanceStatus status={book.status} />}
        {book.voucher_id ? <Link className="font-bold underline" href={`/finance?tab=expenses&center=${book.center_id}#voucher-${book.voucher_id}`}>سند صرف {book.voucher_number}</Link> : null}
        {book.status === 'approved' ? <Link className="font-bold underline" href={`/payroll-print?book=${book.id}`}>كتاب كشف الرواتب</Link> : null}
      </div>
      {rows.length ? (
        <details open={editable}>
          <summary className="min-h-11 cursor-pointer py-2.5 text-sm font-bold text-navy">عرض بنود الكشف ({rows.length})</summary>
        <form className="space-y-3" onSubmit={(e) => { e.preventDefault(); void change('save'); }}>
          <DataTable head={['الموظف', 'الحلقة أو الدورة', 'الدورية', 'العملة', 'الأساسي', 'المكافآت', 'الخصومات', 'الصافي', 'الحضور والغياب', 'البيان']}>
            {rows.map((r, i) => <tr key={r.line_id}>
              <td className={cell}><b>{r.employee}</b>{r.job ? <div>{r.job}</div> : null}</td>
              <td className={cell}>{editable ? <select className={`${inputCls} min-w-36`} aria-label={`الحلقة أو الدورة · ${r.employee}`} value={r.circle_id ?? ''} onChange={(e) => update(i, { circle_id: e.target.value || null })}>
                <option value="">اختر النشاط</option>
                {r.circle_id && !r.circles.some((c) => c.id === r.circle_id) ? <option value={r.circle_id}>{r.circle}</option> : null}
                {r.circles.map((c) => <option value={c.id} key={c.id}>{c.name}</option>)}
              </select> : r.circle ?? (r.section === 'course' ? 'الدورات' : 'التحفيظ')}</td>
              <td className={cell}>{editable ? <select className={`${inputCls} min-w-28`} aria-label={`الدورية · ${r.employee}`} value={r.frequency}
                onChange={(e) => update(i, { frequency: e.target.value as PayrollRow['frequency'] })}>
                <option value="monthly">شهري</option><option value="quarterly">كل ثلاثة أشهر</option>
              </select> : r.frequency === 'monthly' ? 'شهري' : 'كل ثلاثة أشهر'}</td>
              <td className={cell}>{editable ? <select className={inputCls} aria-label={`العملة · ${r.employee}`} value={r.currency}
                onChange={(e) => update(i, { currency: e.target.value })}>{FINANCE_CURRENCIES.map((c) => <option key={c}>{c}</option>)}</select> : r.currency}</td>
              {(['base', 'bonus', 'deduction'] as const).map((key) => <td key={key} className={cell}>
                {editable && (key === 'base' || r.due || r.frequency === 'monthly') ? <input
                  aria-label={`${{ base: 'الأساسي', bonus: 'المكافأة', deduction: 'الخصم' }[key]} · ${r.employee}`}
                  className={`${inputCls} min-w-24`} type="number" dir="ltr" min="0" step="0.01" required={key === 'base'}
                  value={r[key]} onChange={(e) => update(i, { [key]: e.target.value })} /> : financeAmount(r[key])}
              </td>)}
              <td className={cell}>{dirty ? '—' : r.due ? financeAmount(r.net) : 'غير مستحق هذا الشهر'}</td>
              <td className={cell}>{r.user_id ? <span>{r.present} حضور · {r.absent} غياب</span> : '—'}</td>
              <td className={cell}>{book.status === 'approved' && r.due ? <Link className="font-bold underline" href={`/payroll-print?book=${book.id}&employee=${r.line_id}`}>بيان الراتب</Link> : '—'}</td>
            </tr>)}
          </DataTable>
          <p className="text-sm text-ink-muted">الخصم التلقائي للغياب معلّق إلى حين اعتماد قاعدة احتسابه.</p>
          <p className="text-sm font-bold">الإجماليات {dirty ? 'تُحدّث عند حفظ المسودة' : <span dir="ltr">{financeTotals(book.totals) || '—'}</span>}</p>
          {editable ? <div className="flex flex-wrap gap-2">
            <button className={btnPrimary} disabled={disabled}>حفظ المسودة</button>
            <button type="button" className={btnGhost} disabled={disabled || dirty || !Object.keys(book.totals).length}
              onClick={() => change('submit')}>إرسال للمشرف العام</button>
          </div> : null}
        </form>
        </details>
      ) : <Empty>لا توجد إعدادات راتب شهرية أو ربع سنوية لهذا المركز والفترة. أضف بنود الموظفين من قسم إعدادات الرواتب السابقة.</Empty>}
      {book.status === 'submitted' && scope?.can_approve ? <div className="flex flex-wrap gap-2">
        {book.can_approve ? <button className={btnPrimary} disabled={disabled} onClick={() => change('approve')}>اعتماد الكشف وإنشاء السند</button> : null}
        <button className={btnGhost} disabled={disabled} onClick={() => change('return')}>إعادة للمسودة</button>
      </div> : null}
      {action.error ? <Notice kind="error">{action.error}</Notice> : null}
    </div>
  </Card>;
}

export function CenterPayroll({ data, filter }: { data: FinanceData; filter: ReactNode }) {
  const action = useAction();
  const [opened, setOpened] = useState<Book | null>(null);
  const preparers = data.centers.filter((c) => c.can_prepare);
  const books = opened && !data.payroll.some((b) => b.id === opened.id) ? [
    { ...opened, totals: {}, voucher_number: null, voucher_status: null }, ...data.payroll,
  ] : data.payroll;
  return <div className="space-y-5">
    {preparers.length > 0 ? <FinanceLaunch label="إعداد كشف رواتب" icon="calendar" description="اختر المركز والشهر لفتح الكشف.">
      <form className="flex flex-wrap items-end gap-3" onSubmit={(e) => {
        e.preventDefault();
        const form = new FormData(e.currentTarget);
        void action.run(() => rpc<Book>('finance_payroll_action', {
          p_center: form.get('center'), p_period: `${form.get('month')}-01`, p_action: 'prepare',
        }), { success: 'فُتح الكشف. يمكنك مراجعته ضمن الكشوف الشهرية.', onOk: setOpened });
      }}>
        <Field label="المركز" htmlFor="salary-center"><select id="salary-center" name="center" className={inputCls}>{preparers.map((c) => <option value={c.id} key={c.id}>{c.name}</option>)}</select></Field>
        <Field label="شهر الكشف" htmlFor="salary-month"><input id="salary-month" name="month" type="month" required
          defaultValue={preparers[0]?.today.slice(0, 7)} className={inputCls} /></Field>
        <button className={btnPrimary} disabled={!action.ready || action.busy}>فتح الكشف</button>
      </form>
      {action.error ? <Notice kind="error">{action.error}</Notice> : action.done ? <Notice kind="success">{action.done}</Notice> : null}
    </FinanceLaunch> : null}
    {filter}
    {books.length ? books.map((b) => <PayrollBook key={`${b.id}:${b.version}`} book={b} scope={data.centers.find((c) => c.id === b.center_id)} />)
      : <Empty>لا توجد كشوف رواتب ضمن نتائج التصفية.</Empty>}
  </div>;
}
