'use client';

import { PdfDownload } from '@/components/PdfDownload';
import { TableExport } from '@/components/TableExport';
import { KindTag } from '@/components/CircleKind';
import { Table, td } from '@/components/ui';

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
    <Table head={['الحلقة أو الدورة', 'المركز', 'المحفظ / المعلم', 'تصدير', 'كشف بيانات الطلاب']}>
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
          <td className={td}>
            <TableExport report="students-roster" params={{ circle: c.id }} />
          </td>
        </tr>
      ))}
    </Table>
  );
}
