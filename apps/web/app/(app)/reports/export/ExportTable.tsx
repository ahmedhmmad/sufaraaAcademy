'use client';

import type { MouseEvent } from 'react';
import { downloadPdf } from '@/components/PdfDownload';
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

const tags = { hifz: <KindTag type="hifz" />, course: <KindTag type="course" /> };

async function handlePdfClick(event: MouseEvent<HTMLTableSectionElement>) {
  const button = event.target instanceof Element && event.target.closest<HTMLButtonElement>('button[data-pdf-path]');
  if (!button || button.disabled || !button.dataset.pdfPath) return;
  const label = button.textContent;
  const error = button.nextElementSibling;
  if (error?.hasAttribute('data-pdf-error')) error.remove();
  button.disabled = true;
  button.textContent = 'جارٍ إنشاء الملف…';
  try {
    await downloadPdf(button.dataset.pdfPath);
  } catch (e) {
    const alert = document.createElement('span');
    alert.setAttribute('role', 'alert');
    alert.setAttribute('data-pdf-error', '');
    alert.className = 'text-xs font-bold text-bad-fg';
    alert.textContent = (e as Error).message;
    button.after(alert);
  } finally {
    button.disabled = false;
    button.textContent = label;
  }
}

export function ExportTable({ list, m }: { list: ExportCircle[]; m: string }) {
  const link = 'inline-flex h-9 items-center rounded-lg px-3 text-xs font-bold';
  return (
    <div className="export-report-table ui-table overflow-x-auto rounded-xl border border-line">
      <table role="table" className="w-full min-w-[68rem] table-fixed border-collapse text-sm">
        <colgroup>
          {['20%', '14%', '15%', '23%', '28%'].map(width => <col key={width} style={{ width }} />)}
        </colgroup>
        <thead role="rowgroup" className="bg-navy-50 text-primary-container">
          <tr role="row">{['الحلقة أو الدورة', 'المركز', 'المحفظ / المعلم', 'تصدير', 'كشف بيانات الطلاب'].map(label =>
            <th scope="col" role="columnheader" key={label} className="px-4 py-3 text-right text-xs font-bold">{label}</th>
          )}</tr>
        </thead>
        <tbody role="rowgroup" onClick={handlePdfClick} className="divide-y divide-line-soft [&>tr:hover]:bg-[#faf8f3]">
      {list.map((c) => (
        <tr role="row" key={c.id}>
          <td role="cell" className={td}>
            <b className="text-primary-container">{c.name}</b>
            <div className="mt-1">
              {tags[c.type]}
            </div>
          </td>
          <td role="cell" className={td}>{c.center}</td>
          <td role="cell" className={td}>{c.teacher ?? '—'}</td>
          <td role="cell" className={td}>
            <div className="flex flex-wrap gap-2">
              <a href={`/reports/export/${c.id}/excel?m=${m}`} className={`${link} bg-[#1d6f42] text-white`}>
                Excel
              </a>
              <a href={`/report-print/${c.id}?m=${m}&auto=1`} target="_blank" rel="noopener" className={`${link} bg-[#b3261e] text-white`}>
                PDF
              </a>
              <button type="button" data-pdf-path={`/report-print/${c.id}?m=${m}`} className={`${link} bg-navy text-white disabled:opacity-60`}>تنزيل PDF</button>
            </div>
          </td>
          <td role="cell" className={`${td} [&>div]:gap-1 [&_a]:px-2 [&_button]:px-2`}>
            <TableExport delegatedPdf report="students-roster" params={{ circle: c.id }} />
          </td>
        </tr>
      ))}
        </tbody>
      </table>
    </div>
  );
}
