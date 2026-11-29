import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { paginate } from '@/lib/reports/circle-export';
import { loadPaySheet, PAY_HEADERS } from '@/lib/reports/payroll-sheet';
import { requireSession } from '@/lib/server/session';
import { FitTables } from '@/components/FitTables';
import { CenterBook } from './CenterBook';

export const metadata: Metadata = { title: 'كشف رواتب PDF' };

// كشف الرواتب الشهري (D119) على ورق الأكاديمية الرسمي (A4)، كل مركز في صفحاته مع مجموعه.
//   /payroll-print?run=…&center=…&auto=1
export default async function PayrollPrint({ searchParams }: { searchParams: Promise<{ run?: string; center?: string; auto?: string; book?: string; employee?: string }> }) {
  const sp = await searchParams;
  if (sp.book) return <CenterBook id={sp.book} employee={sp.employee} auto={sp.auto} />;
  const contacts = await getAcademyContacts();
  const { supabase } = await requireSession();
  const sheet = await loadPaySheet(supabase, sp.run ?? '', sp.center ?? null);
  if (!sheet) notFound();
  const th = 'border border-navy bg-gold px-1 py-1.5 text-center text-[10px] font-extrabold text-navy';
  const td = 'border border-navy px-1 text-center text-[10px] text-navy';
  const pages = sheet.groups.flatMap((g) => {
    const parts = paginate(g.cells, { first: 17, rest: 21, lastReserve: 1 });
    return (parts.length ? parts : [[]]).map((part, p) => ({ g, part, first: p === 0, last: p === Math.max(parts.length, 1) - 1, offset: parts.slice(0, p).reduce((n, x) => n + x.length, 0) }));
  });

  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <style>{`
        @page { size: A4; margin: 0; }
        @media print { html, body { background: #fff !important; margin: 0; } }
        .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #fff; break-after: page; page-break-after: always; }
        .page:last-child { break-after: auto; page-break-after: auto; }
        @media screen { .page { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
        .page > .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
        .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 10mm; left: 10mm; }
        .row { height: 8.6mm; }
      `}</style>
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={`كشف-رواتب-${sheet.period.replace('/', '-')}`} />
      {pages.map(({ g, part, first, last, offset }, p) => (
        <section key={p} className="page" dir="rtl">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={LETTERHEAD_SRC} alt="" className="lh lh-bg" />
          <LetterheadFooter contacts={contacts} />
          <div className="safe flex flex-col text-ink">
            {first ? (
              <>
                <h1 className="mb-1 text-center text-[16px] font-extrabold text-navy">{sheet.title}</h1>
                <p className="mb-2 text-center text-[11px] font-bold">
                  <span className="text-gold-700">المركز : </span><span className="text-navy">{g.center}</span>
                  <span className="ms-4 text-gold-700">العملة : </span><span className="text-navy">{sheet.currencyAr}</span>
                  {sheet.status === 'draft' ? <span className="ms-4 text-gold-700">(مسودة لم تُعتمد)</span> : null}
                </p>
              </>
            ) : null}
            <table className="rtable w-full border-collapse">
              <thead><tr>{PAY_HEADERS.map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
              <tbody>
                {part.map((r, i) => (
                  <tr key={offset + i} className={`row ${(offset + i) % 2 === 1 ? 'bg-navy-50' : ''}`}>
                    {r.map((v, k) => <td key={k} className={`${td} ${k === 1 || k === 9 ? 'font-bold' : ''} ${k === 1 || k === 3 ? 'text-right' : ''}`}>{v}</td>)}
                  </tr>
                ))}
                {last ? (
                  <tr className="row bg-gold-soft">
                    <td className={`${td} font-extrabold`} colSpan={9}>المجموع: {g.cells.length} موظفاً</td>
                    <td className={`${td} font-extrabold`}>{g.total}</td>
                  </tr>
                ) : null}
              </tbody>
            </table>
          </div>
        </section>
      ))}
    </div>
  );
}
