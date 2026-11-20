import { PdfDownload } from '@/components/PdfDownload';
import { notFound } from 'next/navigation';
import { Badge } from '@/components/ui';
import { EntityHero, Kpi, Section } from '@/components/PageKit';
import { formatQuarters } from '@/lib/quarters';
import { reportStarts } from '@/lib/server/report-starts';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { ReportEditor, type ReportData } from './ReportEditor';

const monthName = (d: string) => new Date(`${d}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });

/** صفحة التقرير الشهري (إعادة هيكلة بطلب المالك، spec/32): ترويسة بالتصدير، ومجاميع الحلقة، ثم الجدول والملاحظات والاعتماد. */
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
  // بداية الحفظ المقترحة من آخر تقرير سابق، للمسودة الحفظية فقط (D106)
  const starts: Record<string, string> = {};
  if (r.status === 'draft' && report.circle.type !== 'course') {
    for (const [sid, s] of Object.entries(await reportStarts(supabase, report.circle.id, r.period))) starts[sid] = s.label;
  }
  const m = r.period.slice(0, 7);
  const rows = report.rows;
  const sum = (k: 'new_quarters' | 'review_quarters') => rows.reduce((s, x) => s + x[k], 0);
  const withNew = rows.filter((x) => x.new_quarters > 0).length;
  const noted = rows.filter((x) => x.teacher_notes).length;

  return (
    <div className="space-y-6">
      <EntityHero
        back={{ href: `/reports/monthly?m=${m}`, label: 'تقارير الشهر' }}
        title={`تقرير ${report.circle.name}`}
        meta={
          <>
            <span>{monthName(r.period)}</span>
            {report.center?.name ? <span>{report.center.name}</span> : null}
            <span>المعلم: {report.teacher ?? 'غير مُعيَّن'}</span>
          </>
        }
        badges={<Badge tone={r.status === 'approved' ? 'green' : 'gold'}>{r.status === 'approved' ? 'معتمد' : 'مسودة'}</Badge>}
        actions={
          canExport ? (
            <div className="flex flex-wrap gap-2">
              <a href={`/report-print/${report.circle.id}?m=${m}&auto=1`} target="_blank" rel="noopener" className="inline-flex h-11 items-center rounded-xl border border-white/30 bg-white/10 px-4 text-sm font-bold text-white">
                تصدير PDF
              </a>
              <PdfDownload path={`/report-print/${report.circle.id}?m=${m}`} className="inline-flex h-11 items-center rounded-xl bg-white px-4 text-sm font-bold text-navy hover:bg-navy-50 disabled:opacity-60" />
              <a href={`/reports/export/${report.circle.id}/excel?m=${m}`} className="inline-flex h-11 items-center rounded-xl border border-gold/40 bg-gold-gradient px-4 text-sm font-bold text-navy-900">
                تصدير Excel
              </a>
            </div>
          ) : undefined
        }
      />

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="الطلاب" value={rows.length} unit="طالب" hint={`${withNew} منهم حفظوا جديداً`} icon="students" accent="navy" />
        <Kpi label="مجموع الحفظ" value={formatQuarters(sum('new_quarters'))} hint={rows.length ? `بمعدل ${formatQuarters(Math.round(sum('new_quarters') / rows.length))} لكل طالب` : undefined} icon="book" accent="gold" />
        <Kpi label="مجموع المراجعة" value={formatQuarters(sum('review_quarters'))} icon="check" accent="green" />
        <Kpi label="ملاحظات المعلم" value={noted} unit={`من ${rows.length}`} hint={noted < rows.length ? 'أضف ملاحظة لكل طالب قبل الاعتماد' : 'لكل طالب ملاحظة'} icon="clipboard" accent="info" />
      </div>

      <Section title="تفاصيل الطلاب" subtitle={r.status === 'approved' ? 'التقرير معتمد ولا يُعدَّل' : 'راجع الأرقام وأضف ملاحظاتك، ثم اعتمد التقرير'}>
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <ReportEditor report={report} starts={starts} />
        </div>
      </Section>
    </div>
  );
}
