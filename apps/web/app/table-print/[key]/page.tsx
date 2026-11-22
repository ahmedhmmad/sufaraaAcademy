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
  // كشفا الحضور بالعرض دائماً (D153): ورق الأكاديمية الرسمي عمودي فقط، فترويسة وتذييل مرسومان بالهوية حتى تصل نسخة عرضية
  const wide = !!report.landscape;
  const pages = paginateReport(report, wide ? { first: report.note ? 12 : 13, rest: 16 } : { first: report.note ? 17 : 18, rest: 21 });
  const th = 'border border-navy bg-gold px-1 py-1 text-center font-extrabold text-navy';
  const td = 'border border-navy px-1 text-center text-navy';

  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <style>{`
        @page { size: A4${wide ? ' landscape' : ''}; margin: 0; }
        @media print { html, body { background: #fff !important; margin: 0; } }
        .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #fff; break-after: page; page-break-after: always; }
        .page:last-child { break-after: auto; page-break-after: auto; }
        @media screen { .page { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
        .page > .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
        .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 12mm; left: 12mm; }
        .page.wide { width: 297mm; height: 210mm; }
        .page.wide > .safe { top: 31mm; bottom: 17mm; right: 10mm; left: 10mm; }
        .rtable th.rt-vert { white-space: normal !important; padding: 2px 0 !important; }
        .rt-vert .vday { display: inline-block; writing-mode: vertical-rl; transform: rotate(180deg); white-space: nowrap; line-height: 1.1; }
        .row { height: 8mm; }
      `}</style>
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={report.file} landscape={wide} />
      {pages.map((items, p) => (
        <section key={p} className={`page${wide ? ' wide' : ''}`} dir="rtl">
          {wide ? (
            <>
              <header className="absolute inset-x-[10mm] top-[6mm] flex items-center justify-between border-b-[1.2mm] border-gold pb-[2mm]">
                <span className="flex items-center gap-[3mm]">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img src="/logo-224.webp" alt="" className="h-[17mm] w-[17mm] rounded-full object-contain" />
                  <span>
                    <b className="block text-[20px] font-extrabold leading-tight text-navy">أكاديمية سفراء القرآن</b>
                    <span className="block text-[11px] font-bold text-gold-700">إدارة الحلقات والعلوم الشرعية</span>
                  </span>
                </span>
                <span className="h-[2mm] w-[60mm] rounded-full bg-gold-gradient" aria-hidden="true" />
              </header>
              <span className="absolute inset-x-[10mm] top-[194mm] h-[0.6mm] bg-gold" aria-hidden="true" />
              <LetterheadFooter contacts={contacts} top="196mm" />
            </>
          ) : (
            <>
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={LETTERHEAD_SRC} alt="" className="lh lh-bg" />
              <LetterheadFooter contacts={contacts} />
            </>
          )}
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
                        <th key={k} className={s.verticalHeads?.includes(k) ? `${th} rt-vert` : th}>
                          {s.verticalHeads?.includes(k) ? (
                            <>
                              <span className="block">{h.split('\n')[0]}</span>
                              <span className="vday">{h.split('\n')[1]}</span>
                            </>
                          ) : (
                            h
                          )}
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
