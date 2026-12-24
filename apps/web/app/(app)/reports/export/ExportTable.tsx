'use client';

import type { MouseEvent } from 'react';
import { downloadPdf } from '@/components/PdfDownload';
import { renderTableExportActions } from '@/components/TableExport';
import { KindTag } from '@/components/CircleKind';
import type { MonthExportCircle } from '@/lib/reports/all-reports';

export type ExportCircle = Pick<MonthExportCircle, 'id' | 'name' | 'type' | 'center' | 'teacher' | 'active'>;

const tags = { hifz: <KindTag cssIcon type="hifz" />, course: <KindTag cssIcon type="course" /> };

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
  const rowsPerGroup = 4;
  const rows = list.map((c) => (
        <tr role="row" key={c.id}>
          <td role="cell">
            <b className="mb-1 block text-primary-container">{c.name}</b>
            {tags[c.type]}
            {c.active ? null : <span className="ms-2 text-xs font-bold text-ink-muted">موقوفة</span>}
          </td>
          <td role="cell">{c.center}</td>
          <td role="cell">{c.teacher ?? '—'}</td>
          <td role="cell">
              <a href={`/reports/export/${c.id}/excel?m=${m}`}>
                Excel
              </a>
              <a href={`/report-print/${c.id}?m=${m}&auto=1`} target="_blank" rel="noopener">
                PDF
              </a>
              <button type="button" data-pdf-path={`/report-print/${c.id}?m=${m}`}>تنزيل PDF</button>
          </td>
          <td role="cell">
            {renderTableExportActions('students-roster', new URLSearchParams({ circle: c.id }).toString(), true)}
          </td>
        </tr>
      ));
  const groups = [];
  for (let i = 0; i < rows.length; i += rowsPerGroup) groups.push(rows.slice(i, i + rowsPerGroup));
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
        {groups.map(group => (
          <tbody key={group[0]?.key} role="rowgroup" onClick={handlePdfClick}
            className="divide-y divide-line-soft [&>tr:hover]:bg-[#faf8f3] [&+tbody]:border-t [&+tbody]:border-line-soft"
            style={{ containIntrinsicBlockSize: `auto ${group.length * 5.5}rem` }}>
            {group}
          </tbody>
        ))}
      </table>
    </div>
  );
}
