import { notFound } from 'next/navigation';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { formatQuarters } from '@/lib/quarters';
import type { ReportData } from '../ReportEditor';
import { PrintButton } from './PrintButton';

/** نسخة للطباعة (وحفظها PDF من المتصفح): ترويسة الأكاديمية، والجدول، والاعتماد. */
export default async function MonthlyReportPrint({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('get_monthly_report', { p_report: id });
  if (error || !data) notFound();
  const report = data as ReportData;
  const month = new Date(`${report.report.period}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  return (
    <div className="mx-auto max-w-4xl bg-white p-8 text-black print:p-0">
      <div className="mb-4 flex items-center justify-between print:hidden">
        <span className="text-sm text-slate-600">استخدم الطباعة واختر «حفظ كـ PDF».</span>
        <PrintButton />
      </div>
      <header className="mb-6 border-b-2 border-[#c9972b] pb-4 text-center">
        <h1 className="text-2xl font-extrabold text-[#0f2352]">أكاديمية سفراء القرآن</h1>
        <h2 className="mt-2 text-lg font-bold">التقرير الشهري: {report.circle.name}</h2>
        <p className="mt-1 text-sm">
          {month} · المركز: {report.center?.name ?? '—'} · المعلم: {report.teacher ?? '—'} · الحالة: {report.report.status === 'approved' ? 'معتمد' : 'مسودة'}
        </p>
      </header>
      <table className="w-full border-collapse text-sm">
        <thead>
          <tr className="bg-[#eef2fb]">
            <th className="border border-slate-300 p-2 text-right">الطالب</th>
            <th className="border border-slate-300 p-2">الحفظ الجديد</th>
            <th className="border border-slate-300 p-2">المراجعة</th>
            <th className="border border-slate-300 p-2">أيام الحضور</th>
            <th className="border border-slate-300 p-2">أتم القرآن</th>
            <th className="border border-slate-300 p-2 text-right">ملاحظات المعلم</th>
          </tr>
        </thead>
        <tbody>
          {report.rows.map((r) => (
            <tr key={r.student_id}>
              <td className="border border-slate-300 p-2">{r.name}</td>
              <td className="border border-slate-300 p-2 text-center">{formatQuarters(r.new_quarters)}</td>
              <td className="border border-slate-300 p-2 text-center">{formatQuarters(r.review_quarters)}</td>
              <td className="border border-slate-300 p-2 text-center">{r.attendance_days}</td>
              <td className="border border-slate-300 p-2 text-center">{r.completed_quran ? 'نعم' : 'لا'}</td>
              <td className="border border-slate-300 p-2">{r.teacher_notes ?? ''}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <footer className="mt-10 grid grid-cols-2 gap-8 text-sm">
        <div>توقيع المعلم: ______________________</div>
        <div>اعتماد الإدارة: ______________________{report.report.approved_at ? ` · ${new Date(report.report.approved_at).toLocaleDateString('ar-EG')}` : ''}</div>
      </footer>
    </div>
  );
}
