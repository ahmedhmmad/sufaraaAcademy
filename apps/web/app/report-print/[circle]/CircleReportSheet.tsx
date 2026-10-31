import {
  courseCells,
  exportFileBase,
  footerFields,
  headerFields,
  hifzCells,
  reportTitle,
  type CircleExport,
} from '@/lib/reports/circle-export';
import { PrintToolbar } from './PrintToolbar';

/** ورقة التقرير على ورق الأكاديمية (عرض فقط؛ الصفحة تجلب البيانات). */
export function CircleReportSheet({ d, auto }: { d: CircleExport; auto: boolean }) {
  const { right, left } = headerFields(d);
  const foot = footerFields(d);
  const course = d.circle.type === 'course';
  const th = 'border border-[#0f2352] bg-[#fff200] px-1.5 py-1 text-center font-extrabold';
  const tdc = 'border border-[#0f2352] px-1.5 py-1 text-center';

  return (
    <div className="report-print min-h-screen bg-slate-200 print:bg-white">
      <style>{`
        @page { size: A4; margin: 0; }
        @media print { html, body { background: #fff !important; } }
        .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .lh-bg { position: fixed; inset: 0; width: 210mm; height: 297mm; z-index: 0; }
        .sheet { position: relative; width: 210mm; min-height: 297mm; margin: 0 auto; background: #fff; }
        @media screen { .sheet { box-shadow: 0 6px 24px rgba(15,35,82,.18); margin: 16px auto; } .lh-bg { position: absolute; height: 100%; min-height: 297mm; object-fit: cover; object-position: top; } }
        .sheet table.frame { position: relative; z-index: 1; width: 100%; border-collapse: collapse; }
        .frame > thead td { height: 64mm; }
        .frame > tfoot td { height: 30mm; }
        .frame td.body { padding: 0 16mm; vertical-align: top; }
        .data thead { display: table-header-group; }
        .data tr { break-inside: avoid; }
      `}</style>
      <PrintToolbar auto={auto} fileName={exportFileBase(d)} />
      <div className="sheet">
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src="/letterhead-a4.webp" alt="" className="lh-bg" />
        <table className="frame">
          <thead>
            <tr>
              <td />
            </tr>
          </thead>
          <tfoot>
            <tr>
              <td />
            </tr>
          </tfoot>
          <tbody>
            <tr>
              <td className="body text-[11.5px] leading-relaxed text-[#16203a]">
                <h1 className="mb-3 text-center text-[17px] font-extrabold text-[#0f2352]">{reportTitle(d.period)}</h1>
                <div className="mb-3 grid grid-cols-2 gap-x-6 gap-y-1 font-bold">
                  <div className="space-y-1">
                    {right.map((f) => (
                      <p key={f.label}>
                        <span className="text-[#9a7420]">{f.label} : </span>
                        {f.value}
                      </p>
                    ))}
                  </div>
                  <div className="space-y-1">
                    {left.map((f) => (
                      <p key={f.label}>
                        <span className="text-[#9a7420]">{f.label} : </span>
                        {f.value}
                      </p>
                    ))}
                  </div>
                </div>

                {course ? (
                  <table className="data w-full border-collapse">
                    <thead>
                      <tr>
                        <th className={`${th} w-8`}>م</th>
                        <th className={th}>اسم الطالب/ـة رباعي</th>
                        <th className={th}>تاريخ الميلاد</th>
                        <th className={th}>عدد أيام الحضور</th>
                        <th className={th}>عدد أيام الغياب</th>
                      </tr>
                    </thead>
                    <tbody>
                      {d.rows.map((r, i) => {
                        const c = courseCells(r);
                        return (
                          <tr key={r.student_id} className={i % 2 ? 'bg-[#f2f2f2]/80' : 'bg-white/70'}>
                            <td className={tdc}>{i + 1}</td>
                            <td className={`${tdc} text-right font-bold`}>{c.name}</td>
                            <td className={`${tdc} tabular-nums`}>{c.birth}</td>
                            <td className={`${tdc} tabular-nums`}>{c.attendance}</td>
                            <td className={`${tdc} tabular-nums`}>{c.absence}</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                ) : (
                  <table className="data w-full border-collapse">
                    <thead>
                      <tr>
                        <th rowSpan={2} className={`${th} w-7`}>م</th>
                        <th rowSpan={2} className={th}>اسم الطالب/ـة رباعي</th>
                        <th colSpan={3} className={th}>الحفظ الجديد</th>
                        <th rowSpan={2} className={`${th} w-14`}>عدد صفحات المراجعة</th>
                        <th rowSpan={2} className={`${th} w-16`}>الحفظ بالكامل</th>
                        <th rowSpan={2} className={`${th} w-12`}>عدد أيام الحضور</th>
                        <th rowSpan={2} className={th}>ملاحظات</th>
                      </tr>
                      <tr>
                        <th className={th}>من السورة آية رقم</th>
                        <th className={th}>إلى السورة آية رقم</th>
                        <th className={`${th} w-12`}>عدد الصفحات</th>
                      </tr>
                    </thead>
                    <tbody>
                      {d.rows.map((r, i) => {
                        const c = hifzCells(r);
                        return (
                          <tr key={r.student_id} className={i % 2 ? 'bg-[#f2f2f2]/80' : 'bg-white/70'}>
                            <td className={tdc}>{i + 1}</td>
                            <td className={`${tdc} text-right font-bold`}>{c.name}</td>
                            <td className={tdc}>{c.from}</td>
                            <td className={tdc}>{c.to}</td>
                            <td className={`${tdc} tabular-nums`}>{c.pages}</td>
                            <td className={`${tdc} tabular-nums`}>{c.review}</td>
                            <td className={tdc}>{c.memorized}</td>
                            <td className={`${tdc} tabular-nums`}>{c.attendance}</td>
                            <td className={`${tdc} text-right`}>{c.notes}</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                )}
                {d.rows.length === 0 ? <p className="mt-2 text-center">لا طلاب مسجَّلون في هذا الشهر.</p> : null}

                {foot.map((f) => (
                  <p key={f.label} className="mt-4 font-bold">
                    <span className="text-[#9a7420]">{f.label} : </span>
                    <span dir="ltr">{f.value}</span>
                  </p>
                ))}
                <div className="mt-8 grid grid-cols-2 gap-8 font-bold" style={{ breakInside: 'avoid' }}>
                  <p>توقيع {course ? 'المعلم/ـة' : 'المحفظ/ـة'}: ......................</p>
                  <p>
                    اعتماد الإدارة: ......................
                    {d.report?.approved_at ? <span className="block text-[10px] font-normal">معتمد في {d.report.approved_at.slice(0, 10)}</span> : null}
                  </p>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  );
}
