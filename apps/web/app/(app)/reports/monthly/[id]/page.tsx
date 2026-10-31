import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { ReportEditor, type ReportData } from './ReportEditor';

const monthName = (d: string) => new Date(`${d}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });

/** صفحة التقرير الشهري: الأرقام المحسوبة، وملاحظات المعلم، والاعتماد، والتصدير. */
export default async function MonthlyReportPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('get_monthly_report', { p_report: id });
  if (error) {
    if (error.message === 'forbidden' || error.message === 'not_found') notFound();
    throw new Error(error.message);
  }
  const report = data as ReportData;
  const r = report.report;
  // التصدير بنموذج الأكاديمية (D80) لمن يملك reports.export على هذه الحلقة فقط
  const { data: exportable } = await supabase.rpc('list_exportable_circles');
  const canExport = ((exportable ?? []) as { id: string }[]).some((c) => c.id === report.circle.id);
  const m = r.period.slice(0, 7);
  return (
    <>
      <PageHeader
        title={`تقرير ${report.circle.name}`}
        subtitle={`${report.center?.name ?? ''} · ${monthName(r.period)} · المعلم: ${report.teacher ?? 'غير مُعيَّن'}`}
        actions={
          <>
            <Link href="/reports/monthly" className="text-sm text-navy underline-offset-2 hover:underline">
              كل التقارير
            </Link>
            {canExport ? (
              <>
                <a
                  href={`/report-print/${report.circle.id}?m=${m}&auto=1`}
                  target="_blank"
                  rel="noopener"
                  className="inline-flex h-10 items-center rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container"
                >
                  تصدير PDF
                </a>
                <a href={`/reports/export/${report.circle.id}/excel?m=${m}`} className="inline-flex h-10 items-center rounded-xl bg-primary px-4 text-sm font-bold text-white">
                  تصدير Excel
                </a>
              </>
            ) : null}
          </>
        }
      />
      <div className="mb-4">
        <Badge tone={r.status === 'approved' ? 'green' : 'gold'}>{r.status === 'approved' ? 'معتمد' : 'مسودة'}</Badge>
      </div>
      <Card>
        <ReportEditor report={report} />
      </Card>
    </>
  );
}
