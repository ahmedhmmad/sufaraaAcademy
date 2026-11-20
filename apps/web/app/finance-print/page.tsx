import type { Metadata } from 'next';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { notFound } from 'next/navigation';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { FitTables } from '@/components/FitTables';

export const metadata: Metadata = { title: 'التقرير المالي' };

interface Row { code: string; name: string; type: string; currency: string; debit: number; credit: number }
const th = 'border border-navy bg-gold text-navy px-1 py-1 text-center text-[10px] font-extrabold';
const tdc = 'border border-navy px-1 py-1 text-center text-[10px]';
const n = (v: number) => Number(v).toLocaleString('en-US', { maximumFractionDigits: 3 });
const DATE = /^\d{4}-\d{2}-\d{2}$/;

/** التقرير المالي لفترة على ورق الأكاديمية: الإيرادات والمصروفات وميزان المراجعة، لكل عملة */
export default async function FinancePrint({ searchParams }: { searchParams: Promise<{ from?: string; to?: string }> }) {
  const contacts = await getAcademyContacts();
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  if (!can(me, 'finance.read')) notFound();
  const today = new Date().toISOString().slice(0, 10);
  const from = sp.from && DATE.test(sp.from) ? sp.from : `${today.slice(0, 7)}-01`;
  const to = sp.to && DATE.test(sp.to) ? sp.to : today;
  const { data, error } = await supabase.rpc('finance_report', { p_from: from, p_to: to });
  if (error) notFound();
  const rows = (data ?? []) as Row[];
  const currencies = [...new Set(rows.map((r) => r.currency))];

  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <style>{`
        @page { size: A4; margin: 0; }
        @media print { html, body { background: #fff !important; margin: 0; } }
        .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #fff; break-after: page; }
        .page:last-child { break-after: auto; }
        @media screen { .page { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
        .page > .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
        .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 15mm; left: 15mm; }
      `}</style>
      <FitTables />
      <PrintToolbar auto={false} fileName={`التقرير المالي ${from}`} />
      {(currencies.length ? currencies : ['']).map((c) => {
        const list = rows.filter((r) => r.currency === c);
        const income = list.filter((r) => r.type === 'income').reduce((s, r) => s + Number(r.credit) - Number(r.debit), 0);
        const expense = list.filter((r) => r.type === 'expense').reduce((s, r) => s + Number(r.debit) - Number(r.credit), 0);
        return (
          <section key={c} className="page">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={LETTERHEAD_SRC} alt="" className="lh" />
            <LetterheadFooter contacts={contacts} />
            <div className="safe text-[11px] text-ink">
              <h1 className="mb-2 text-center text-[16px] font-extrabold text-navy">التقرير المالي {c ? `(${c})` : ''}</h1>
              <div className="mb-3 grid grid-cols-2 gap-x-6 font-bold leading-6">
                {(
                  [
                    ['الفترة', `من ${from} إلى ${to}`],
                    ['الإيرادات', n(income)],
                    ['المصروفات', n(expense)],
                    ['الصافي', n(income - expense)],
                  ] as const
                ).map(([k, v]) => (
                  <p key={k}>
                    <span className="text-gold-700">{k} : </span>
                    <span className="text-navy">{v}</span>
                  </p>
                ))}
              </div>
              {list.length ? (
                <table className="rtable w-full border-collapse">
                  <thead>
                    <tr>
                      <th className={th}>الرمز</th>
                      <th className={th}>الحساب</th>
                      <th className={th}>مدين</th>
                      <th className={th}>دائن</th>
                    </tr>
                  </thead>
                  <tbody>
                    {list.map((r, i) => (
                      <tr key={r.code} className={i % 2 ? 'bg-navy-50/90' : 'bg-white/75'}>
                        <td className={tdc} dir="ltr">{r.code}</td>
                        <td className={`${tdc} text-right font-bold`}>{r.name}</td>
                        <td className={tdc}>{n(r.debit)}</td>
                        <td className={tdc}>{n(r.credit)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              ) : (
                <p className="text-center text-navy">لا عمليات في هذه الفترة.</p>
              )}
            </div>
          </section>
        );
      })}
    </div>
  );
}
