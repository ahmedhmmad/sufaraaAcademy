import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { FitTables } from '@/components/FitTables';
import { getAcademyContacts } from '@/components/LetterheadFooter';
import { ReportSheetStyles } from '@/app/report-print/[circle]/CircleReportSheet';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { reportFileBase, type WeeklyReport } from '@/lib/reports/weekly-admin';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { WeeklyPages } from './WeeklyPages';

export const metadata: Metadata = { title: 'التقرير الإداري PDF' };

// نسخة PDF للتقرير الإداري (spec/127، spec/128) على ورق الأكاديمية الرسمي. الصلاحية من القاعدة (weekly_report.manage).
export default async function WeeklyReportPrint({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ auto?: string }> }) {
  const [{ id }, sp] = await Promise.all([params, searchParams]);
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  // يفتحها المستخدم، ويفتحها الخادم باسمه عند «تنزيل PDF»: هنا تُسجَّل طباعة مدير القسم، قبل القراءة ليُكتب «بانتظار الاعتماد»
  const printed = await supabase.rpc('record_weekly_admin_print', { p_report: id });
  const [{ data, error }, contacts] = await Promise.all([supabase.rpc('get_weekly_admin_report', { p_report: id }), getAcademyContacts()]);
  if (error) {
    if (error.message === 'forbidden' || error.message === 'not_found') notFound();
    throw new Error(error.message);
  }
  if (printed.error) throw new Error(printed.error.message);
  const r = data as WeeklyReport;
  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <ReportSheetStyles />
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={reportFileBase(r)} />
      <WeeklyPages r={r} contacts={contacts} />
    </div>
  );
}
