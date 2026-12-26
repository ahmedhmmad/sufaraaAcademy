import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { FitTables } from '@/components/FitTables';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { ReportSheetStyles } from '@/app/report-print/[circle]/CircleReportSheet';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { attendanceRate, metricLabel, reportFileBase, reportPages, STATUS_AR, weekLabel, type Block, type CenterRow, type Metric, type WeeklyReport } from '@/lib/reports/weekly-admin';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export const metadata: Metadata = { title: 'التقرير الإداري الأسبوعي PDF' };

const th = 'border border-navy bg-gold px-2 py-1 text-center font-extrabold text-navy';
const cell = 'border border-navy px-2 py-1.5 text-center text-navy';
const PRINTED: Metric[] = ['circles', 'students', 'recorded', 'present', 'marks', 'reports_approved', 'reports_draft'];
const star = (row: CenterRow, m: Metric) => `${row.values[m]}${row.cells[m].edited !== null ? ' *' : ''}`;

function BlockView({ b }: { b: Block }) {
  switch (b.type) {
    case 'heading':
      return <h2 className="mb-1.5 mt-3 border-b-2 border-gold pb-0.5 text-[16px] font-extrabold text-navy">{b.text}</h2>;
    case 'text':
      return <p className="mb-1 text-[14px] leading-[1.6] text-ink">{b.text}</p>;
    case 'note':
      return <p className="mt-1 text-[11px] text-ink-muted">{b.text}</p>;
    case 'sign':
      return (
        <div className="mt-8 flex justify-between text-[14px] font-extrabold text-gold-700">
          <span>إعداد : ..............................</span>
          <span>التوقيع : ..............................</span>
        </div>
      );
    case 'works':
      return (
        <table className="w-full table-fixed border-collapse text-[13px] leading-[1.55]">
          <thead><tr><th className={`${th} w-[9mm]`}>م</th><th className={`${th} w-[50mm]`}>العمل</th><th className={th}>التفاصيل والنتيجة</th><th className={`${th} w-[18mm]`}>الحالة</th></tr></thead>
          <tbody>
            {b.rows.map(({ n, row }) => (
              <tr key={n} className={n % 2 ? '' : 'bg-navy-50'}>
                <td className={cell}>{n}</td><td className={`${cell} break-words font-extrabold`}>{row.title}</td><td className={`${cell} break-words !text-right`}>{row.details}</td><td className={cell}>{STATUS_AR[row.status]}</td>
              </tr>
            ))}
          </tbody>
        </table>
      );
    case 'steps':
      return (
        <table className="w-full table-fixed border-collapse text-[13px] leading-[1.55]">
          <thead><tr><th className={`${th} w-[9mm]`}>م</th><th className={th}>المطلوب</th><th className={`${th} w-[42mm]`}>المسؤول</th><th className={`${th} w-[34mm]`}>الموعد</th></tr></thead>
          <tbody>
            {b.rows.map(({ n, row }) => (
              <tr key={n} className={n % 2 ? '' : 'bg-navy-50'}>
                <td className={cell}>{n}</td><td className={`${cell} break-words !text-right`}>{row.title}</td><td className={`${cell} break-words`}>{row.owner || '—'}</td><td className={`${cell} break-words`}>{row.due || '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      );
    case 'facts':
      return (
        <table className="rtable w-full border-collapse">
          <thead><tr><th className={th}>المركز</th>{PRINTED.map((m) => <th key={m} className={th}>{metricLabel(m, b.kind)}</th>)}<th className={th}>{'نسبة\nالحضور'}</th></tr></thead>
          <tbody>
            {b.rows.map((row, i) => (
              <tr key={row.center_id} className={i % 2 ? 'bg-navy-50' : ''} style={{ height: '8mm' }}>
                <td className={cell}>{row.center}</td>{PRINTED.map((m) => <td key={m} className={cell}>{star(row, m)}</td>)}<td className={cell}>{attendanceRate(row.values)}</td>
              </tr>
            ))}
            {b.total ? (
              <tr className="bg-gold-soft" style={{ height: '8mm' }}>
                <td className={cell}>المجموع</td>{PRINTED.map((m) => <td key={m} className={cell}>{b.total![m]}</td>)}<td className={cell}>{attendanceRate(b.total)}</td>
              </tr>
            ) : null}
          </tbody>
        </table>
      );
  }
}

// نسخة PDF للتقرير الإداري الأسبوعي (spec/127) على ورق الأكاديمية الرسمي. الصلاحية من القاعدة (weekly_report.manage).
export default async function WeeklyReportPrint({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ auto?: string }> }) {
  const [{ id }, sp] = await Promise.all([params, searchParams]);
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const [{ data, error }, contacts] = await Promise.all([supabase.rpc('get_weekly_admin_report', { p_report: id }), getAcademyContacts()]);
  if (error) {
    if (error.message === 'forbidden' || error.message === 'not_found') notFound();
    throw new Error(error.message);
  }
  const r = data as WeeklyReport;
  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <ReportSheetStyles />
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={reportFileBase(r.week_start)} />
      {reportPages(r).map((blocks, p) => (
        <section key={p} className="page" dir="rtl">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={LETTERHEAD_SRC} alt="" className="lh" />
          <LetterheadFooter contacts={contacts} />
          <div className="safe">
            {p === 0 ? (
              <header className="mb-1 text-center">
                <h1 className="text-[21px] font-extrabold text-navy">التقرير الإداري الأسبوعي{r.status === 'draft' ? ' (مسودة)' : ''}</h1>
                <p className="mt-1 text-[14px] font-bold"><span className="text-gold-700">الفترة : </span><span className="text-navy">{weekLabel(r.week_start, r.week_end)}</span></p>
              </header>
            ) : null}
            {blocks.map((b, i) => <BlockView key={i} b={b} />)}
          </div>
        </section>
      ))}
    </div>
  );
}
