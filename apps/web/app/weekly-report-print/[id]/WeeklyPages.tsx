import { LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { LANDSCAPE_SAFE, LandscapeLetterhead } from '@/components/LandscapeLetterhead';
import type { AcademyContacts } from '@/lib/contacts';
import { COURSE_TYPES, isLandscape, metricLabel, paperTitle, periodLabel, reportPages, showValue, STATUS_AR, type Block, type CenterRow, type Metric, type WeeklyReport } from '@/lib/reports/weekly-admin';

const th = 'border border-navy bg-gold px-2 py-1 text-center font-extrabold text-navy';
const cell = 'border border-navy px-2 py-1.5 text-center text-navy';
// حشو أقل: صف المراكز 8mm مهما كان حجم خط الجدول
const factCell = 'border border-navy px-2 py-1 text-center text-navy';
// النجمة لتعديل قيمة من الموقع؛ وما لا مصدر له إفادة لا تعديل
const star = (row: CenterRow, m: Metric) => `${showValue(row.values[m])}${row.cells[m]?.edited != null && row.cells[m]!.site !== null ? ' *' : ''}`;

function FactsBlock({ b }: { b: Extract<Block, { type: 'facts' }> }) {
  const { metrics, computed, key } = b.view;
  const { kind, period } = b.table;
  return (
    <table className="rtable w-full border-collapse">
      {key === 'types' ? (
        <thead>
          <tr>
            <th rowSpan={2} className={th}>المركز</th>
            <th rowSpan={2} className={th}>{metricLabel('students', kind, period)}</th>
            {COURSE_TYPES.map((t) => <th key={t.key} colSpan={2} className={th}>{t.label}</th>)}
            <th rowSpan={2} className={th}>{metricLabel('other_events', kind, period)}</th>
            {computed.map((c) => <th key={c.label} rowSpan={2} className={th}>{c.label}</th>)}
          </tr>
          <tr>{COURSE_TYPES.flatMap((t) => [<th key={`c${t.key}`} className={th}>العدد</th>, <th key={`g${t.key}`} className={th}>{t.done}</th>])}</tr>
        </thead>
      ) : (
        <thead><tr><th className={th}>المركز</th>{metrics.map((m) => <th key={m} className={th}>{metricLabel(m, kind, period)}</th>)}{computed.map((c) => <th key={c.label} className={th}>{c.label}</th>)}</tr></thead>
      )}
      <tbody>
        {b.rows.map((row, i) => (
          <tr key={row.center_id} className={i % 2 ? 'bg-navy-50' : ''} style={{ height: '8mm' }}>
            <td className={factCell}>{row.center}</td>{metrics.map((m) => <td key={m} className={factCell}>{star(row, m)}</td>)}{computed.map((c) => <td key={c.label} className={factCell}>{c.get(row.values)}</td>)}
          </tr>
        ))}
        {b.total ? (
          <tr className="bg-gold-soft" style={{ height: '8mm' }}>
            <td className={factCell}>المجموع</td>{metrics.map((m) => <td key={m} className={factCell}>{showValue(b.total![m])}</td>)}{computed.map((c) => <td key={c.label} className={factCell}>{c.get(b.total!)}</td>)}
          </tr>
        ) : null}
      </tbody>
    </table>
  );
}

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
        <div className="mt-5 flex justify-between text-[14px] font-extrabold text-gold-700">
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
      return <FactsBlock b={b} />;
  }
}

/** صفحات التقرير على ورق الأكاديمية. ارتفاع كل كتلة هنا يقابله تقديره في reportPages */
export function WeeklyPages({ r, contacts }: { r: WeeklyReport; contacts: AcademyContacts | null }) {
  const pages = reportPages(r);
  // جدول أنواع الدورات صفحته عرضية؛ وعند وجودها لكل صفحة خطها فلا يصغّر عرضه بقية الجداول
  const mixed = pages.some(isLandscape);
  return (
    <>
      {mixed ? (
        <style>{`
          @page wr-land { size: A4 landscape; margin: 0; }
          .page.wr-land { page: wr-land; width: 297mm; height: 210mm; }
          .page.wr-land > .safe { top: ${LANDSCAPE_SAFE.top}mm; bottom: ${LANDSCAPE_SAFE.bottom}mm; }
        `}</style>
      ) : null}
      {pages.map((blocks, p) => {
        const land = isLandscape(blocks);
        return (
          <section key={p} className={land ? 'page wr-land' : 'page'} dir="rtl" data-fit={mixed ? '' : undefined}>
            {land ? <LandscapeLetterhead contacts={contacts} /> : (
              <>
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img src={LETTERHEAD_SRC} alt="" className="lh" />
                <LetterheadFooter contacts={contacts} />
              </>
            )}
            <div className="safe">
              {p === 0 ? (
                <header className="mb-1 text-center">
                  <h1 className="text-[21px] font-extrabold text-navy">{paperTitle(r)}</h1>
                  <p className="mt-1 text-[14px] font-bold"><span className="text-gold-700">الفترة : </span><span className="text-navy">{periodLabel(r.period_type, r.week_start, r.week_end)}</span></p>
                </header>
              ) : null}
              {blocks.map((b, i) => <BlockView key={i} b={b} />)}
            </div>
          </section>
        );
      })}
    </>
  );
}
