import type { Metadata } from 'next';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { paginate } from '@/lib/reports/circle-export';
import { courseListCells, LIST_TEXT, listDate, type ListKind } from '@/lib/reports/courses-list-xlsx';
import { loadCirclesList } from '@/lib/server/circles-list';
import { requireSession } from '@/lib/server/session';
import { FitTables } from '@/components/FitTables';

export const metadata: Metadata = { title: 'كشف PDF' };

// نسخة PDF لكشف الحلقات أو الدورات القائمة (D112) على ورق الأكاديمية الرسمي (A4)، والمحتوى في المنطقة الآمنة
// بين الترويسة والتذييل. تُحفظ PDF من نافذة الطباعة في المتصفح.   /circles-list-print?type=course|hifz&auto=1
export default async function CirclesListPrint({ searchParams }: { searchParams: Promise<{ type?: string; auto?: string }> }) {
  const contacts = await getAcademyContacts();
  const sp = await searchParams;
  const kind: ListKind = sp.type === 'hifz' ? 'hifz' : 'course';
  const t = LIST_TEXT[kind];
  const { supabase, me } = await requireSession();
  const rows = await loadCirclesList(supabase, me, kind);
  const cells = courseListCells(rows);
  const today = new Date().toISOString().slice(0, 10);
  const pages = paginate(cells, { first: 18, rest: 21, lastReserve: 1 });
  const total = rows.reduce((n, r) => n + r.students, 0);
  const th = 'border border-navy bg-gold px-1 py-1.5 text-center text-[10px] font-extrabold text-navy';
  const td = 'border border-navy px-1 text-center text-[10px] text-navy';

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
        .row { height: 8.6mm; }
      `}</style>
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={`${t.file}-${today}`} />
      {(pages.length ? pages : [[]]).map((part, p) => {
        const offset = pages.slice(0, p).reduce((n, x) => n + x.length, 0);
        const last = p === Math.max(pages.length, 1) - 1;
        return (
          <section key={p} className="page" dir="rtl">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={LETTERHEAD_SRC} alt="" className="lh lh-bg" />
            <LetterheadFooter contacts={contacts} />
            <div className="safe flex flex-col text-ink">
              {p === 0 ? (
                <>
                  <h1 className="mb-1 text-center text-[16px] font-extrabold text-navy">{t.title}</h1>
                  <p className="mb-2 text-center text-[11px] font-bold">
                    <span className="text-gold-700">بتاريخ : </span>
                    <span className="text-navy">{listDate(today)}</span>
                  </p>
                </>
              ) : null}
              <table className="rtable w-full border-collapse">
                <thead>
                  <tr>
                    {t.headers.map((h) => (
                      <th key={h} className={th}>{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {part.map((r, i) => (
                    <tr key={offset + i} className={`row ${(offset + i) % 2 === 1 ? 'bg-navy-50' : ''}`}>
                      {r.map((v, k) => (
                        <td key={k} className={`${td} ${k === 3 ? 'font-bold' : ''} ${k >= 1 && k <= 3 ? 'text-right' : ''}`}>{v}</td>
                      ))}
                    </tr>
                  ))}
                  {last ? (
                    <tr className="row bg-gold-soft font-extrabold">
                      <td className={`${td} font-extrabold`} colSpan={6}>المجموع: {rows.length} {t.unit}</td>
                      <td className={`${td} font-extrabold`}>{total}</td>
                      <td className={td} />
                    </tr>
                  ) : null}
                </tbody>
              </table>
              {!cells.length ? <p className="mt-4 text-center text-sm text-ink-muted">لا {kind === 'hifz' ? 'حلقات' : 'دورات'} قائمة.</p> : null}
            </div>
          </section>
        );
      })}
    </div>
  );
}
