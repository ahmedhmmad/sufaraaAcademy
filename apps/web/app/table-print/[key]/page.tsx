import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { FitTables } from '@/components/FitTables';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { paginateReport } from '@/lib/reports/table-report';
import { REPORT_TABLES } from '@/lib/server/report-tables';
import { requireSession } from '@/lib/server/session';

export const metadata: Metadata = { title: 'تقرير PDF' };

// نسخة PDF لشاشات التقارير الجدولية (D137) على ورق الأكاديمية الرسمي (A4)، والمحتوى في المنطقة الآمنة بين
// الترويسة والتذييل؛ رأس كل جدول يتكرر في الصفحات التي يمتد إليها. /table-print/<key>?<فلاتر الشاشة>&auto=1
export default async function TablePrint({ params, searchParams }: { params: Promise<{ key: string }>; searchParams: Promise<Record<string, string | undefined>> }) {
  const [{ key }, sp] = await Promise.all([params, searchParams]);
  const load = REPORT_TABLES[key];
  if (!load) notFound();
  const { supabase, me } = await requireSession();
  const report = await load(supabase, me, sp);
  if (!report) notFound();
  const contacts = await getAcademyContacts();
  const pages = paginateReport(report, { first: report.note ? 17 : 18, rest: 21 });
  const th = 'border border-navy bg-gold px-1 py-1 text-center font-extrabold text-navy';
  const td = 'border border-navy px-1 text-center text-navy';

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
        .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 12mm; left: 12mm; }
        .row { height: 8mm; }
      `}</style>
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={report.file} />
      {pages.map((items, p) => (
        <section key={p} className="page" dir="rtl">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={LETTERHEAD_SRC} alt="" className="lh lh-bg" />
          <LetterheadFooter contacts={contacts} />
          <div className="safe flex flex-col text-ink">
            {p === 0 ? (
              <>
                <h1 className="mb-1 text-center text-[16px] font-extrabold text-navy">{report.title}</h1>
                {report.meta.length ? (
                  <p className="mb-1 flex flex-wrap justify-center gap-x-5 text-center text-[11px] font-bold">
                    {report.meta.map(([k, v]) => (
                      <span key={k}>
                        <span className="text-gold-700">{k} : </span>
                        <span className="text-navy">{v}</span>
                      </span>
                    ))}
                  </p>
                ) : null}
                {report.note ? <p className="mb-1 text-center text-[9px] text-ink-muted">{report.note}</p> : null}
              </>
            ) : null}
            {items.map((it, i) => {
              if (it.kind === 'heading') {
                return (
                  <h2 key={i} className="mb-1 mt-2 border-b-2 border-gold pb-0.5 text-[15px] font-extrabold text-navy">
                    {it.text}
                  </h2>
                );
              }
              const s = report.sections[it.section]!;
              return (
                <table key={i} className="rtable mb-2 w-full border-collapse">
                  <thead>
                    <tr>
                      {s.headers.map((h, k) => (
                        <th key={k} className={th}>
                          {h}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {it.rows.map(({ cells, index }) => (
                      <tr key={index} className={`row ${index % 2 === 1 ? 'bg-navy-50' : ''}`}>
                        {cells.map((v, k) => (
                          <td key={k} className={`${td} ${s.textCols?.includes(k) ? 'text-right' : ''}`}>
                            {v}
                          </td>
                        ))}
                      </tr>
                    ))}
                    {it.total && s.total ? (
                      <tr className="row bg-gold-soft">
                        <td className={`${td} font-extrabold`} colSpan={s.total.span}>
                          {s.total.label}
                        </td>
                        {s.total.values.map((v, k) => (
                          <td key={k} className={`${td} font-extrabold`}>
                            {v}
                          </td>
                        ))}
                      </tr>
                    ) : null}
                    {it.empty ? (
                      <tr className="row">
                        <td className={`${td} text-ink-muted`} colSpan={s.headers.length}>
                          {s.empty ?? 'لا بيانات'}
                        </td>
                      </tr>
                    ) : null}
                  </tbody>
                </table>
              );
            })}
          </div>
        </section>
      ))}
    </div>
  );
}
