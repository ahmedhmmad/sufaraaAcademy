import { LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import type { AcademyContacts } from '@/lib/contacts';
import { slashDay } from '@/lib/activities';
import {
  activityCells,
  courseCells,
  courseHasBook,
  honoreeRows,
  exportFileBase,
  footerFields,
  headerFields,
  hifzCells,
  membershipFields,
  paginate,
  reportTitle,
  type CircleExport,
  type CircleExportRow,
  sheetWorkingDays,
} from '@/lib/reports/circle-export';
import { PrintToolbar } from './PrintToolbar';
import { FitTables } from '@/components/FitTables';

// ورقة التقرير على ورق الأكاديمية (عرض فقط؛ الصفحة تجلب البيانات).
// الألوان رموز الهوية البصرية في Tailwind (gold و navy و ink)، كما في Excel (lib/brand.ts) و CLAUDE.md.
// كل صفحة A4 مستقلة: الورقة الرسمية خلفيةً، والمحتوى في المنطقة الآمنة بين ترويستها وتذييلها.
// التقسيم إلى صفحات صريح (صفوف بارتفاع ثابت وعدد محدد لكل صفحة) فلا يتداخل الجدول مع الترويسة في الصفحات التالية.

const th = 'border border-navy bg-gold text-navy px-0.5 py-1 text-center text-[9px] font-extrabold leading-snug';
const tdc = 'border border-navy px-1 text-center';

function HifzTable({ rows, offset, workingDays }: { rows: CircleExportRow[]; offset: number; workingDays: number | null }) {
  return (
    <table className="rtable data w-full table-fixed border-collapse">
      <thead>
        <tr>
          <th rowSpan={2} className={th}>م</th>
          <th rowSpan={2} className={th}>اسم الطالب/ـة رباعي</th>
          <th rowSpan={2} className={th}>برنامج الطالب</th>
          <th colSpan={3} className={th}>الحفظ الجديد</th>
          <th rowSpan={2} className={th}>صفحات المراجعة</th>
          <th rowSpan={2} className={th}>الحفظ بالكامل</th>
          <th rowSpan={2} className={th}>أيام الحضور</th>
          <th rowSpan={2} className={th}>ملاحظات</th>
        </tr>
        <tr>
          <th className={th}>من سورة/آية</th>
          <th className={th}>إلى سورة/آية</th>
          <th className={th}>الصفحات</th>
        </tr>
      </thead>
      <tbody>
        {rows.map((r, i) => {
          const c = hifzCells(r, workingDays);
          return (
            <tr key={r.student_id} className={(offset + i) % 2 ? 'row bg-navy-50/90' : 'row bg-white/75'}>
              <td className={tdc}>{offset + i + 1}</td>
              <td className={`${tdc} text-right font-bold`}><span className="clamp">{c.name}</span></td>
              <td className={`${tdc} text-[9px]`}>{c.program}</td>
              <td className={`${tdc} text-[10px]`}>{c.from}</td>
              <td className={`${tdc} text-[10px]`}>{c.to}</td>
              <td className={`${tdc} tabular-nums`}>{c.pages}</td>
              <td className={`${tdc} tabular-nums`}>{c.review}</td>
              <td className={`${tdc} text-[10px]`}>{c.memorized}</td>
              <td className={`${tdc} tabular-nums`}>{c.attendance}</td>
              <td className={`${tdc} rt-wrap`}><span className="clamp">{c.notes}</span></td>
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}

function CourseTable({ rows, offset, book = false }: { rows: CircleExportRow[]; offset: number; book?: boolean }) {
  return (
    <table className="rtable data w-full table-fixed border-collapse">
      <thead>
        <tr>
          <th className={th}>م</th>
          <th className={th}>اسم الطالب/ـة رباعي</th>
          <th className={th}>تاريخ الميلاد</th>
          <th className={th}>عدد أيام الحضور</th>
          <th className={th}>عدد أيام الغياب</th>
          {book ? (
            <>
              <th className={th}>{'صفحات الشهر\nمن الكتاب'}</th>
              <th className={th}>{'نسبة إنجاز\nالكتاب'}</th>
            </>
          ) : (
            <th className={th}>سورة القراءة الحالية</th>
          )}
        </tr>
      </thead>
      <tbody>
        {rows.map((r, i) => {
          const c = courseCells(r);
          return (
            <tr key={r.student_id} className={(offset + i) % 2 ? 'row bg-navy-50/90' : 'row bg-white/75'}>
              <td className={tdc}>{offset + i + 1}</td>
              <td className={`${tdc} text-right font-bold`}><span className="clamp">{c.name}</span></td>
              <td className={`${tdc} tabular-nums`}>{c.birth}</td>
              <td className={`${tdc} tabular-nums`}>{c.attendance}</td>
              <td className={`${tdc} tabular-nums`}>{c.absence}</td>
              {book ? (
                <>
                  <td className={tdc}>{c.pages}</td>
                  <td className={`${tdc} tabular-nums`}>{c.percent}</td>
                </>
              ) : (
                <td className={tdc}>{c.surah}</td>
              )}
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}

/** تنسيق صفحات A4 على ورق الأكاديمية: مشترك بين تقرير الحلقة والملف المجمَّع (D284) */
export function ReportSheetStyles() {
  return (
    <style>{`
      @page { size: A4; margin: 0; }
      @media print { html, body { background: #fff !important; margin: 0; } }
      .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
      .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #fff; break-after: page; page-break-after: always; }
      .report-print > .page:last-child, .report-print > [data-fit]:last-child > .page:last-child { break-after: auto; page-break-after: auto; }
      @media screen { .page { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
      .page > .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
      .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 15mm; left: 15mm; }
      .data .row { height: 8.6mm; }
      .data td { font-size: 10px; line-height: 1.25; overflow: hidden; }
      .clamp { display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
    `}</style>
  );
}

export function CircleReportSheet({ d, auto, contacts }: { d: CircleExport; auto: boolean; contacts: AcademyContacts | null }) {
  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <ReportSheetStyles />
      <FitTables />
      <PrintToolbar auto={auto} fileName={exportFileBase(d)} />
      <CircleReportPages d={d} contacts={contacts} />
    </div>
  );
}

/** تقسيم التقرير إلى صفحات: جدول الطلاب، ثم «الأنشطة والفعاليات» و«المكرَّمون» إن وُجدت (D141) */
function reportLayout(d: CircleExport) {
  const { right, left } = headerFields(d);
  const course = d.circle.type === 'course';
  // الصفحة الأولى تحمل الترويسة فتتسع لصفوف أقل؛ والأخيرة تترك مكاناً للتوقيعات (والواتساب في الدورة)
  // سطر ترويسة إضافي (الدروس المنجزة أو عدد اللقاءات، D108) يأخذ مكان صف في الصفحة الأولى
  const extraLines = Math.max(0, Math.max(right.length, left.length) - (course ? 4 : 3));
  // أحوال الطلاب وتشكّل الحلقة (D189) فوق التوقيعات في الصفحة الأخيرة: كل سطر بمكان صف (والطويل بصفين)
  const noteRows = membershipFields(d).reduce((n, f) => n + (f.value.length > 110 ? 2 : 1), 0);
  const pages = paginate(d.rows, { first: (course ? 17 : 16) - extraLines, rest: course ? 21 : 19, lastReserve: (course ? 4 : 3) + noteRows });
  return { pages, extra: activityPages(d) };
}

/** عدد صفحات التقرير، لفهرس الملف المجمَّع (D284) */
export function reportPageCount(d: CircleExport): number {
  const { pages, extra } = reportLayout(d);
  return pages.length + extra.length;
}

/** صفحات تقرير حلقة واحدة. filePage: رقم صفحته الأولى في الملف المجمَّع (D284)، فيُكتب بجانب رقم صفحة التقرير اسم الحلقة (ليس في ترويسة التحفيظ) ورقم صفحة الملف */
export function CircleReportPages({ d, contacts, filePage }: { d: CircleExport; contacts: AcademyContacts | null; filePage?: number }) {
  const { right, left } = headerFields(d);
  const foot = footerFields(d);
  const course = d.circle.type === 'course';
  const title = reportTitle(d.period);
  const notes = membershipFields(d);
  const { pages, extra } = reportLayout(d);
  const total = pages.length + extra.length;
  const inFile = (n: number) => (filePage ? ` · ${d.circle.name} · صفحة الملف ${filePage + n}` : '');

  return (
    <>
      {pages.map((rows, p) => {
        const offset = pages.slice(0, p).reduce((n, x) => n + x.length, 0);
        const last = p === pages.length - 1;
        return (
          <section key={p} className="page">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={LETTERHEAD_SRC} alt="" className="lh" />
            <LetterheadFooter contacts={contacts} />
            <div className="safe flex flex-col text-[11px] text-ink">
              {p === 0 ? (
                <>
                  <h1 className="mb-2 text-center text-[16px] font-extrabold text-navy">{title}</h1>
                  <div className="mb-2 grid grid-cols-2 gap-x-6 font-bold leading-6">
                    <div>
                      {right.map((f) => (
                        <p key={f.label}>
                          <span className="text-gold-700">{f.label} : </span>
                          <span dir={f.label === 'رقم الواتساب' ? 'ltr' : undefined}>{f.value}</span>
                        </p>
                      ))}
                    </div>
                    <div>
                      {left.map((f) => (
                        <p key={f.label}>
                          <span className="text-gold-700">{f.label} : </span>
                          {f.value}
                        </p>
                      ))}
                    </div>
                  </div>
                </>
              ) : (
                <p className="mb-2 text-center text-[12px] font-bold text-navy">
                  تابع {title} — {d.circle.name}
                </p>
              )}
              {rows.length ? (course ? <CourseTable rows={rows} offset={offset} book={courseHasBook(d)} /> : <HifzTable rows={rows} offset={offset} workingDays={sheetWorkingDays(d)} />) : <p className="mt-4 text-center">لا طلاب مسجَّلون في هذا الشهر.</p>}
              {last ? (
                <div className="mt-auto pt-3 font-bold">
                  {notes.length ? (
                    <div className="mb-3 space-y-1 border-t-2 border-gold pt-1.5 text-[10px] leading-5">
                      {notes.map((f) => (
                        <p key={f.label}>
                          <span className="text-gold-700">{f.label} : </span>
                          <span className="text-navy">{f.value}</span>
                        </p>
                      ))}
                    </div>
                  ) : null}
                  {foot.map((f) => (
                    <p key={f.label} className="mb-3">
                      <span className="text-gold-700">{f.label} : </span>
                      <span dir="ltr">{f.value}</span>
                    </p>
                  ))}
                  <div className="grid grid-cols-2 gap-8">
                    <p>توقيع {course ? 'المعلم/ـة' : 'المحفظ/ـة'}: ......................</p>
                    <p>
                      اعتماد الإدارة: ......................
                      {d.report?.approved_at ? <span className="block text-[9px] font-normal">معتمد في {d.report.approved_at.slice(0, 10)}</span> : null}
                    </p>
                  </div>
                </div>
              ) : null}
              <p className="mt-1 text-center text-[9px] text-ink-muted">
                صفحة {p + 1} من {total}{inFile(p)}
              </p>
            </div>
          </section>
        );
      })}
      {extra.map((part, k) => (
        <section key={`a${k}`} className="page">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={LETTERHEAD_SRC} alt="" className="lh" />
          <LetterheadFooter contacts={contacts} />
          <div className="safe flex flex-col text-[11px] text-ink">
            <p className="mb-2 text-center text-[12px] font-bold text-navy">
              تابع {title} — {d.circle.name}
            </p>
            {part.acts.length ? (
              <>
                <h2 className="mb-1 border-b-2 border-gold pb-0.5 text-[14px] font-extrabold text-navy">الأنشطة والفعاليات</h2>
                <table className="rtable data mb-3 w-full border-collapse">
                  <thead>
                    <tr>
                      {['م', 'الفعالية', 'التاريخ', 'النوع', 'الحضور', 'ملاحظة التنفيذ'].map((h) => (
                        <th key={h} className={th}>{h}</th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {part.acts.map(({ a, n }) => {
                      const c = activityCells(a);
                      return (
                        <tr key={a.id} className={n % 2 ? 'row bg-navy-50/90' : 'row bg-white/75'}>
                          <td className={tdc}>{n + 1}</td>
                          <td className={`${tdc} font-bold`}>{c.title}</td>
                          <td className={`${tdc} tabular-nums`}>{c.date}</td>
                          <td className={tdc}>{c.kind}</td>
                          <td className={`${tdc} tabular-nums`}>{c.attendees}</td>
                          <td className={`${tdc} rt-wrap`}><span className="clamp">{c.note}</span></td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </>
            ) : null}
            {part.honorees.length ? (
              <>
                <h2 className="mb-1 border-b-2 border-gold pb-0.5 text-[14px] font-extrabold text-navy">المكرَّمون</h2>
                <table className="rtable data w-full border-collapse">
                  <thead>
                    <tr>
                      {['م', 'اسم الطالب/ـة', 'سبب التكريم', 'الفعالية'].map((h) => (
                        <th key={h} className={th}>{h}</th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {part.honorees.map(({ h, n }) => (
                      <tr key={n} className={n % 2 ? 'row bg-navy-50/90' : 'row bg-white/75'}>
                        <td className={tdc}>{n + 1}</td>
                        <td className={`${tdc} font-bold`}>{h.name}</td>
                        <td className={tdc}>{h.reason}</td>
                        <td className={tdc}>{h.activity}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </>
            ) : null}
            {part.days.length ? (
              <>
                <h2 className="mb-1 mt-2 border-b-2 border-gold pb-0.5 text-[14px] font-extrabold text-navy">ملخص أنشطة الشهر</h2>
                <table className="rtable data w-full border-collapse">
                  <thead>
                    <tr>
                      {['م', 'النشاط', 'التاريخ', 'من شهده'].map((h) => (
                        <th key={h} className={th}>{h}</th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {part.days.map(({ x, n }) => (
                      <tr key={n} className={n % 2 ? 'row bg-navy-50/90' : 'row bg-white/75'}>
                        <td className={tdc}>{n + 1}</td>
                        <td className={`${tdc} font-bold`}>{x.text}</td>
                        <td className={`${tdc} tabular-nums`}>{slashDay(x.date)}</td>
                        <td className={tdc}>{x.who}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </>
            ) : null}
            <p className="mt-auto pt-1 text-center text-[9px] text-ink-muted">
              صفحة {pages.length + k + 1} من {total}{inFile(pages.length + k)}
            </p>
          </div>
        </section>
      ))}
    </>
  );
}

const ACT_PAGE = 18; // صفوف في صفحة الأنشطة (عنوان القسم ورأسه يأخذان مكان صفين)

/** يوزّع الفعاليات ثم المكرَّمين على صفحات إضافية؛ المكرَّمون يلحقون الفعاليات في صفحتها إن اتسعت */
function activityPages(d: CircleExport) {
  const acts = (d.activities ?? []).map((a, n) => ({ a, n }));
  const honorees = honoreeRows(d.activities).map((h, n) => ({ h, n }));
  const days = (d.dayActivities ?? []).map((x, n) => ({ x, n }));
  const out: { acts: typeof acts; honorees: typeof honorees; days: typeof days }[] = [];
  for (let i = 0; i < acts.length; i += ACT_PAGE - 2) out.push({ acts: acts.slice(i, i + ACT_PAGE - 2), honorees: [], days: [] });
  let i = 0;
  while (i < honorees.length) {
    const lastPage = out[out.length - 1];
    const used = lastPage ? lastPage.acts.length + 2 + (lastPage.honorees.length ? lastPage.honorees.length + 2 : 0) : ACT_PAGE;
    const room = ACT_PAGE - used - 2;
    if (lastPage && room >= 1) {
      lastPage.honorees.push(...honorees.slice(i, i + room));
      i += room;
    } else {
      out.push({ acts: [], honorees: honorees.slice(i, i + ACT_PAGE - 2), days: [] });
      i += ACT_PAGE - 2;
    }
  }
  // D246: «ملخص أنشطة الشهر» آخر التقرير، يلحق ما قبله في صفحته إن اتسعت
  let j = 0;
  while (j < days.length) {
    const lastPage = out[out.length - 1];
    const used = lastPage ? (lastPage.acts.length ? lastPage.acts.length + 2 : 0) + (lastPage.honorees.length ? lastPage.honorees.length + 2 : 0) + (lastPage.days.length ? lastPage.days.length + 2 : 0) : ACT_PAGE;
    const room = ACT_PAGE - used - (lastPage?.days.length ? 0 : 2);
    if (lastPage && room >= 1) {
      lastPage.days.push(...days.slice(j, j + room));
      j += room;
    } else {
      out.push({ acts: [], honorees: [], days: days.slice(j, j + ACT_PAGE - 2) });
      j += ACT_PAGE - 2;
    }
  }
  return out;
}
