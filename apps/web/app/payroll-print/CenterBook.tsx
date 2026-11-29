import { notFound } from 'next/navigation';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { FitTables } from '@/components/FitTables';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { paginate } from '@/lib/reports/circle-export';
import { requireSession } from '@/lib/server/session';
import { financeAmount, financeTotals, type Amounts, type PayrollRow } from '@/lib/finance-workflows';
import { UUID_RE } from '@/lib/uuid';

interface Document {
  period: string; center: string; approved_at: string; voucher: number; rows: PayrollRow[]; totals: Amounts;
}

export async function CenterBook({ id, employee, auto }: { id: string; employee?: string; auto?: string }) {
  if (!UUID_RE.test(id) || (employee && !UUID_RE.test(employee))) notFound();
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('finance_payroll_document', { p_id: id, p_line: employee ?? null });
  if (error || !data) notFound();
  const book = data as Document;
  const contacts = await getAcademyContacts();
  const title = employee ? 'بيان راتب' : 'كتاب كشف الرواتب';
  const parts = paginate(book.rows, { first: 15, rest: 18, lastReserve: 2 });
  const headers = ['الموظف', 'الحلقة أو الدورة', 'فترة الاستحقاق', 'العملة', 'الأساسي', 'المكافآت', 'الخصومات', 'الصافي'];
  const td = 'border border-navy px-1 py-2 text-center text-[10px]';
  return <div className="bg-navy-100 print:bg-white">
    <style>{`
      @page { size: A4; margin: 0; }
      .finance-book * { print-color-adjust: exact; -webkit-print-color-adjust: exact; }
      .finance-book { position: relative; width: 210mm; height: 297mm; background: white; break-after: page; overflow: hidden; }
      .finance-book:last-child { break-after: auto; }
      .finance-book .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
      .finance-book .safe { position: absolute; top: 68mm; bottom: 31mm; right: 11mm; left: 11mm; }
      @media screen { .finance-book { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
    `}</style>
    <FitTables />
    <PrintToolbar auto={auto === '1'} fileName={`${title}-${book.period.slice(0, 7)}`} />
    {parts.map((rows, page) => <section className="finance-book" dir="rtl" key={page}>
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src={LETTERHEAD_SRC} alt="" className="lh lh-bg" />
      <LetterheadFooter contacts={contacts} />
      <div className="safe space-y-2 text-navy">
        {page === 0 ? <>
          <h1 className="text-center text-lg font-extrabold">{title}</h1>
          <p className="text-center text-xs font-bold">{book.center} · {book.period.slice(0, 7)} · سند صرف {book.voucher}</p>
          <p className="text-center text-xs">تاريخ الاعتماد {book.approved_at.slice(0, 10)}</p>
        </> : null}
        <table className="rtable w-full border-collapse">
          <thead><tr>{headers.map((h) => <th key={h} className={`${td} bg-gold font-bold`}>{h}</th>)}</tr></thead>
          <tbody>{rows.map((r, i) => <tr key={r.line_id} className={i % 2 ? 'bg-navy-50' : undefined}>
            <td className={td}>{r.employee}</td><td className={td}>{r.circle ?? (r.section === 'course' ? 'الدورات' : 'التحفيظ')}</td>
            <td className={td}>{r.frequency === 'quarterly' ? `${r.from.slice(0, 7)} – ${book.period.slice(0, 7)}` : book.period.slice(0, 7)}</td>
            <td className={td}>{r.currency}</td>
            {[r.base, r.bonus, r.deduction, r.net].map((v, i) => <td key={i} className={td} dir="ltr">{financeAmount(v)}</td>)}
          </tr>)}</tbody>
        </table>
        {page === parts.length - 1 ? <p className="rounded bg-gold-soft p-2 text-center text-xs font-bold">الإجمالي <span dir="ltr">{financeTotals(book.totals) || '0'}</span></p> : null}
      </div>
    </section>)}
  </div>;
}
