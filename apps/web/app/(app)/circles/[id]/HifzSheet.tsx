'use client';

import { MonthSelect } from '@/components/MonthSelect';
import { PdfDownload } from '@/components/PdfDownload';
// «سجل المتابعة» لحلقة التحفيظ (بطلب المالك 2026-11-19، يكمّل D122): كشف الشهر نفسه الذي يُطبع PDF ويُصدَّر Excel
// (الحفظ الجديد من/إلى وصفحاته، والمراجعة، والحفظ بالكامل، وأيام الحضور، والملاحظات). يُبنى من الأعمال اليومية، فلا إدخال هنا.
import { useRouter } from 'next/navigation';
import { btnGhost, inputCls } from '@/components/ui';
import { headerFields, hifzCells, reportTitle, sheetWorkingDays, type CircleExport } from '@/lib/reports/circle-export';
import { TeacherSheetUpload } from '@/components/TeacherSheetUpload';

const th = 'border border-navy bg-gold px-2 py-1.5 text-center text-xs font-extrabold text-navy';
const td = 'border border-navy px-2 py-1 text-center text-sm text-navy';

export function HifzSheet({ d, circleId, month }: { d: CircleExport; circleId: string; month: string }) {
  const router = useRouter();
  const { right, left } = headerFields(d);
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <label className="text-sm font-bold text-gold-700">الشهر : <MonthSelect value={month} onChange={(v) => v && router.push(`?tab=sheet&m=${v}`)} className={`${inputCls} ms-1 w-44`} /></label>
        <a className={btnGhost} href={`/report-print/${circleId}?m=${month}`} target="_blank" rel="noreferrer">PDF</a>
        <PdfDownload path={`/report-print/${circleId}?m=${month}`} className={btnGhost} />
        <a className={btnGhost} href={`/reports/export/${circleId}/excel?m=${month}`}>Excel</a>
      </div>
      <TeacherSheetUpload circleId={circleId} month={month} teacher={d.teacher?.name ?? null} center={d.center?.name ?? null} />
      <div className="rounded-2xl border border-line bg-white p-4 shadow-card">
        <h3 className="mb-3 text-center text-lg font-extrabold text-navy">{reportTitle(d.period)}</h3>
        <div className="grid gap-x-8 gap-y-1 text-sm sm:grid-cols-2">
          {[right, left].map((col, k) => (
            <div key={k} className="space-y-1">
              {col.map((f) => <div key={f.label}><span className="font-bold text-gold-700">{f.label} : </span><span className="font-bold text-navy">{f.value}</span></div>)}
            </div>
          ))}
        </div>
        <div className="mt-4 overflow-x-auto">
          <table className="w-full min-w-[56rem] border-collapse">
            <thead>
              <tr>
                <th rowSpan={2} className={th}>م</th>
                <th rowSpan={2} className={th}>اسم الطالب/ـة</th>
                <th rowSpan={2} className={th}>برنامج الطالب</th>
                <th colSpan={3} className={th}>الحفظ الجديد</th>
                <th rowSpan={2} className={th}>صفحات المراجعة</th>
                <th rowSpan={2} className={th}>الحفظ بالكامل</th>
                <th rowSpan={2} className={th}>أيام الحضور</th>
                <th rowSpan={2} className={th}>ملاحظات</th>
              </tr>
              <tr><th className={th}>من سورة/آية</th><th className={th}>إلى سورة/آية</th><th className={th}>الصفحات</th></tr>
            </thead>
            <tbody>
              {d.rows.map((r, i) => {
                const c = hifzCells(r, sheetWorkingDays(d));
                return (
                  <tr key={r.student_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                    <td className={td}>{i + 1}</td>
                    <td className={`${td} text-right font-bold`}>{c.name}</td>
                    <td className={`${td} text-xs`}>{c.program}</td>
                    <td className={`${td} text-xs`}>{c.from}</td>
                    <td className={`${td} text-xs`}>{c.to}</td>
                    <td className={`${td} tabular-nums`}>{c.pages}</td>
                    <td className={`${td} tabular-nums`}>{c.review}</td>
                    <td className={`${td} text-xs`}>{c.memorized}</td>
                    <td className={`${td} tabular-nums`}>{c.attendance}</td>
                    <td className={`${td} text-right text-xs`}>{c.notes}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {!d.rows.length ? <p className="mt-3 text-center text-sm text-ink-muted">لا طلاب في الحلقة في هذا الشهر.</p> : null}
        </div>
        <p className="mt-3 text-xs text-ink-muted">يُبنى من أعمال الطلاب اليومية وحضورهم؛ ويُعدَّل بتعديل تلك الأعمال أو من التقرير الشهري للحلقة.</p>
      </div>
    </div>
  );
}
