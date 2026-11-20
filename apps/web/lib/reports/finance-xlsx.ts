// ملفات Excel للتقارير المالية (10-3): التقرير المالي، والمتبرعون، وكشف الحساب؛ ورقة لكل عملة،
// بالهوية البصرية (رأس ذهبي بنص كحلي، تظليل كحلي فاتح، حدود كحلية، تسمية الحقل بالذهبي الداكن). خادم فقط (exceljs).
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { polishWorkbook } from './xlsx-polish';

const NAVY = { argb: argb(BRAND.navy) };
const EDGE = { style: 'thin' as const, color: NAVY };
const THIN: Partial<ExcelJS.Borders> = { top: EDGE, left: EDGE, bottom: EDGE, right: EDGE };
const GOLD: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
const ZEBRA: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };

export interface Sheet {
  name: string;
  title: string;
  info: [string, string][];
  columns: { title: string; width: number; money?: boolean }[];
  rows: (string | number | null)[][];
  total?: (string | number | null)[];
}

export function buildSheetsWorkbook(sheets: Sheet[]): ExcelJS.Workbook {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'أكاديمية سفراء القرآن';
  for (const s of sheets) {
    const ws = wb.addWorksheet(s.name.slice(0, 31), { views: [{ rightToLeft: true }], pageSetup: { paperSize: 9, orientation: 'portrait', fitToPage: true, fitToWidth: 1, fitToHeight: 0 } });
    const n = s.columns.length;
    ws.columns = s.columns.map((c) => ({ width: c.width }));
    ws.mergeCells(1, 1, 1, n);
    ws.getCell(1, 1).value = s.title;
    ws.getCell(1, 1).font = { bold: true, size: 16, color: NAVY };
    ws.getCell(1, 1).alignment = { horizontal: 'center' };
    const label = { bold: true, color: { argb: argb(BRAND.goldText) } };
    const value = { bold: true, color: NAVY };
    s.info.forEach(([k, v], i) => {
      ws.mergeCells(2 + i, 1, 2 + i, n);
      ws.getCell(2 + i, 1).value = { richText: [{ text: `${k} : `, font: label }, { text: v, font: value }] };
      ws.getCell(2 + i, 1).alignment = { horizontal: 'right', readingOrder: 'rtl' };
    });
    const head = 3 + s.info.length;
    s.columns.forEach((c, i) => {
      const cell = ws.getCell(head, i + 1);
      cell.value = c.title;
      cell.fill = GOLD;
      cell.font = { bold: true, color: NAVY };
      cell.border = THIN;
      cell.alignment = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
    });
    ws.getRow(head).height = 26;
    const put = (r: number, vals: (string | number | null)[], bold: boolean, zebra: boolean) =>
      vals.forEach((v, k) => {
        const cell = ws.getCell(r, k + 1);
        cell.value = v ?? '';
        cell.border = THIN;
        cell.font = { bold, color: NAVY };
        if (zebra) cell.fill = ZEBRA;
        if (s.columns[k]?.money && typeof v === 'number') cell.numFmt = '#,##0.###';
        cell.alignment = { horizontal: typeof v === 'number' ? 'center' : 'right', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
      });
    s.rows.forEach((row, i) => put(head + 1 + i, row, false, i % 2 === 1));
    if (s.total) put(head + 1 + s.rows.length, s.total, true, false);
  }
  return polishWorkbook(wb);
}
