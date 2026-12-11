import { PdfDownload } from '@/components/PdfDownload';
// زرّا تصدير شاشة تقرير (D137): PDF على ورق الأكاديمية و Excel بهويتها، بفلاتر الشاشة الحالية نفسها.
type ExportProps = { report: string; params: Record<string, string | null | undefined>; delegatedPdf?: boolean };

export function TableExport(props: ExportProps) {
  return <div className="flex flex-wrap items-center gap-2"><TableExportActions {...props} /></div>;
}

export function TableExportActions({ report, params, delegatedPdf = false }: ExportProps) {
  const q = new URLSearchParams(Object.entries(params).filter((e): e is [string, string] => !!e[1])).toString();
  return renderTableExportActions(report, q, delegatedPdf);
}

export function renderTableExportActions(report: string, q: string, delegatedPdf: boolean) {
  return (
    <>
      <a href={`/table-print/${report}?${q ? `${q}&` : ''}auto=1`} target="_blank" rel="noopener" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-primary-container bg-white px-4 text-sm font-bold text-primary-container hover:bg-navy-50">
        نسخة PDF
      </a>
      {delegatedPdf ? (
        <button type="button" data-pdf-path={`/table-print/${report}${q ? `?${q}` : ''}`} className="inline-flex h-11 items-center rounded-xl bg-navy px-4 text-sm font-bold text-white hover:bg-navy-900 disabled:opacity-60">تنزيل PDF</button>
      ) : <PdfDownload path={`/table-print/${report}${q ? `?${q}` : ''}`} />}
      <a href={`/reports/table/${report}/excel${q ? `?${q}` : ''}`} className="inline-flex h-11 items-center rounded-xl border border-gold/40 bg-gold-gradient px-4 text-sm font-bold text-navy-900">
        تصدير Excel
      </a>
    </>
  );
}
