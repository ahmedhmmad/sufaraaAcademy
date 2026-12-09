'use client';

import { PdfDownload } from '@/components/PdfDownload';
import { TableExport } from '@/components/TableExport';
import { KindTag } from '@/components/CircleKind';
import { td } from '@/components/ui';

export interface ExportCircle {
  id: string;
  name: string;
  type: 'hifz' | 'course';
  center: string;
  teacher: string | null;
}

export function ExportTable({ list, m }: { list: ExportCircle[]; m: string }) {
  const link = 'inline-flex h-9 items-center rounded-lg px-3 text-xs font-bold';
  return (
    <div className="ui-table overflow-x-auto rounded-xl border border-line">
      <table className="w-full min-w-[68rem] table-fixed border-collapse text-sm">
        <colgroup>
          {['20%', '14%', '15%', '23%', '28%'].map(width => <col key={width} style={{ width }} />)}
        </colgroup>
        <thead className="bg-navy-50 text-primary-container">
          <tr>{['الحلقة أو الدورة', 'المركز', 'المحفظ / المعلم', 'تصدير', 'كشف بيانات الطلاب'].map(label =>
            <th key={label} className="px-4 py-3 text-right text-xs font-bold">{label}</th>
          )}</tr>
        </thead>
        <tbody className="divide-y divide-line-soft [&>tr:hover]:bg-[#faf8f3]">
      {list.map((c) => (
        <tr key={c.id}>
          <td className={td}>
            <b className="text-primary-container">{c.name}</b>
            <div className="mt-1">
              <KindTag type={c.type} />
            </div>
          </td>
          <td className={td}>{c.center}</td>
          <td className={td}>{c.teacher ?? '—'}</td>
          <td className={td}>
            <div className="flex flex-wrap gap-2">
              <a href={`/reports/export/${c.id}/excel?m=${m}`} className={`${link} bg-[#1d6f42] text-white`}>
                Excel
              </a>
              <a href={`/report-print/${c.id}?m=${m}&auto=1`} target="_blank" rel="noopener" className={`${link} bg-[#b3261e] text-white`}>
                PDF
              </a>
              <PdfDownload path={`/report-print/${c.id}?m=${m}`} label="تنزيل PDF" className={`${link} bg-navy text-white disabled:opacity-60`} />
            </div>
          </td>
          <td className={`${td} [&>div]:gap-1 [&_a]:px-2 [&_button]:px-2`}>
            <TableExport report="students-roster" params={{ circle: c.id }} />
          </td>
        </tr>
      ))}
        </tbody>
      </table>
    </div>
  );
}
