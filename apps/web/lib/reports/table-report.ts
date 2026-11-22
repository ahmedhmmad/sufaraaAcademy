// تصدير شاشات التقارير الجدولية (D137، طلب المالك 2026-11-20: «كل شاشات التقارير تحتاج PDF وExcel»):
// وصف واحد للتقرير (عنوان، وحقول ترويسة، وأقسام لكل منها رأس وصفوف ومجموع) يُبنى منه ملف Excel بهوية الأكاديمية
// (رأس ذهبي بنص كحلي، وتظليل كحلي فاتح متناوب، وحدود كحلية، ثم تنسيق xlsx-polish الموحّد)، ونسخة PDF على ورقها الرسمي
// (components/TableReportPrint) — فلا تختلف أرقام الملفين ولا أرقام الشاشة.
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { polishWorkbook } from './xlsx-polish';

export type CellValue = string | number;

export interface ReportSection {
  /** عنوان القسم فوق جدوله (مثل اسم المركز أو «الأكثر تثبيتاً») */
  heading?: string;
  /** رؤوس الأعمدة؛ \n يقسم الرأس على سطرين */
  headers: string[];
  rows: CellValue[][];
  /** صف المجموع: تسمية تمتد على أول span عمود، ثم القيم لبقية الأعمدة */
  total?: { label: string; span: number; values: CellValue[] };
  /** أعمدة نصية تُحاذى يميناً في PDF (الأسماء)؛ رقم العمود من 0 */
  textCols?: number[];
  /** نص يظهر بدل الجدول إن لم تكن صفوف */
  empty?: string;
  /** أعمدة رأسها يُكتب عمودياً (أيام الشهر باسم اليوم كاملاً، D153)؛ رقم العمود من 0 */
  verticalHeads?: number[];
}

export interface TableReport {
  title: string;
  /** اسم الملف بلا امتداد */
  file: string;
  /** حقول الترويسة: [التسمية، القيمة] مثل ['الفترة', 'من 2026/11/01 إلى 2026/11/20'] */
  meta: [string, string][];
  /** سطر توضيحي تحت الترويسة (مفتاح الرموز مثلاً) */
  note?: string;
  sections: ReportSection[];
  /** الورقة بالعرض دائماً (كشفا الحضور، D153) */
  landscape?: boolean;
}

/** أعمدة أيام الجمعة بين أعمدة الأيام العمودية (D153)؛ رقم العمود من 0 */
export const fridayCols = (s: ReportSection) => (s.verticalHeads ?? []).filter((k) => s.headers[k]?.split('\n')[1] === 'الجمعة');

/** 2026-10-05 ← 2026/10/05 (لا ينقلب في سطر عربي) */
export const slashDate = (d: string | null | undefined) => (d ? d.slice(0, 10).replace(/-/g, '/') : '—');
export const rate = (n: number, d: number) => (d > 0 ? `${Math.round((n / d) * 100)}%` : '—');

export function buildTableWorkbook(report: TableReport): ExcelJS.Workbook {
  const width = Math.max(1, ...report.sections.map((s) => s.headers.length));
  const navy = { argb: argb(BRAND.navy) };
  const edge = { style: 'thin' as const, color: navy };
  const border: Partial<ExcelJS.Borders> = { top: edge, left: edge, bottom: edge, right: edge };
  const center: Partial<ExcelJS.Alignment> = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
  const label = { bold: true, color: { argb: argb(BRAND.goldText) } };
  const value = { bold: true, color: navy };
  const fill = (hex: string): ExcelJS.Fill => ({ type: 'pattern', pattern: 'solid', fgColor: { argb: argb(hex) } });

  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet(report.title.slice(0, 31), { views: [{ rightToLeft: true }], pageSetup: { paperSize: 9, orientation: report.landscape || width > 9 ? 'landscape' : 'portrait', fitToPage: true, fitToWidth: 1, fitToHeight: 0 } });
  ws.columns = Array.from({ length: width }, () => ({ width: 8 }));

  let r = 1;
  const banner = (v: ExcelJS.CellValue, font: Partial<ExcelJS.Font>, height?: number) => {
    ws.mergeCells(r, 1, r, width);
    const c = ws.getCell(r, 1);
    c.value = v;
    c.font = font;
    c.alignment = center;
    if (height) ws.getRow(r).height = height;
    r += 1;
  };
  banner(report.title, { bold: true, size: 16, color: navy }, 26);
  if (report.meta.length) {
    banner({ richText: report.meta.flatMap(([k, v], i) => [{ text: `${i ? '      ' : ''}${k} : `, font: label }, { text: v, font: value }]) }, {});
  }
  if (report.note) banner(report.note, { color: { argb: argb(BRAND.inkMuted) } });

  for (const s of report.sections) {
    r += 1;
    if (s.heading) banner(s.heading, { bold: true, size: 13, color: navy }, 22);
    const vert = s.verticalHeads ?? [];
    const friday = fridayCols(s);
    const headCell = (c: ExcelJS.Cell, rotate = false) => {
      c.font = { bold: true, color: navy };
      c.fill = fill(BRAND.gold);
      c.alignment = rotate ? { ...center, textRotation: 90 } : center;
      c.border = border;
    };
    if (vert.length) {
      // أيام الشهر (D153): صف لأرقامها في مستوى واحد، وصف لأسمائها كاملة عمودياً في مستوى واحد؛ وبقية الرؤوس تمتد على الصفين
      const nums = ws.getRow(r);
      const names = ws.getRow(r + 1);
      s.headers.forEach((h, k) => {
        if (vert.includes(k)) {
          const [n, d] = h.split('\n');
          nums.getCell(k + 1).value = n ?? h;
          names.getCell(k + 1).value = d ?? '';
          headCell(nums.getCell(k + 1));
          headCell(names.getCell(k + 1), true);
        } else {
          nums.getCell(k + 1).value = h;
          headCell(nums.getCell(k + 1));
          headCell(names.getCell(k + 1));
          ws.mergeCells(r, k + 1, r + 1, k + 1);
        }
      });
      r += 2;
    } else {
      const head = ws.getRow(r);
      head.values = s.headers;
      head.eachCell((c) => headCell(c));
      r += 1;
    }
    if (!s.rows.length && !s.total) {
      ws.mergeCells(r, 1, r, s.headers.length);
      const c = ws.getCell(r, 1);
      c.value = s.empty ?? 'لا بيانات';
      c.font = { color: navy };
      c.alignment = center;
      for (let k = 1; k <= s.headers.length; k++) ws.getCell(r, k).border = border;
      r += 1;
    }
    s.rows.forEach((vals, i) => {
      const row = ws.getRow(r);
      row.values = vals;
      for (let k = 1; k <= s.headers.length; k++) {
        const c = row.getCell(k);
        c.font = { color: navy };
        c.alignment = center;
        c.border = border;
        // عمود الجمعة مظلَّل للتفرقة (D153)
        if (friday.includes(k - 1)) c.fill = fill(BRAND.goldSoft);
        else if (i % 2 === 1) c.fill = fill(BRAND.navyLight);
      }
      r += 1;
    });
    if (s.total) {
      const row = ws.getRow(r);
      if (s.total.span > 1) ws.mergeCells(r, 1, r, s.total.span);
      row.getCell(1).value = s.total.label;
      s.total.values.forEach((v, i) => (row.getCell(s.total!.span + 1 + i).value = v));
      for (let k = 1; k <= s.headers.length; k++) {
        const c = row.getCell(k);
        c.font = { bold: true, color: navy };
        c.alignment = center;
        c.border = border;
        c.fill = fill(BRAND.goldSoft);
      }
      r += 1;
    }
  }
  return polishWorkbook(wb);
}

// ---- تقسيم نسخة PDF على صفحات الورق الرسمي ----
export type PrintItem =
  | { kind: 'heading'; text: string }
  | { kind: 'table'; section: number; rows: { cells: CellValue[]; index: number }[]; total: boolean; empty: boolean };

const UNITS = { heading: 1.5, header: 2, row: 1 };

/** يوزّع الأقسام على صفحات بسعة ثابتة بوحدات الصف؛ رأس الجدول يتكرر في كل صفحة يمتد إليها القسم، ولا يبقى عنوان قسم وحيداً أسفل صفحة. */
export function paginateReport(report: TableReport, opts: { first: number; rest: number }): PrintItem[][] {
  const pages: PrintItem[][] = [[]];
  let left = opts.first;
  const newPage = () => {
    pages.push([]);
    left = opts.rest;
  };
  const page = () => pages[pages.length - 1]!;
  report.sections.forEach((s, si) => {
    const rows = s.rows.map((cells, index) => ({ cells, index }));
    const tail = s.total || !rows.length ? 1 : 0;
    // العنوان مع الرأس وصف واحد على الأقل
    const need = (s.heading ? UNITS.heading : 0) + UNITS.header + 1 + (rows.length <= 1 ? tail : 0);
    if (left < need && page().length) newPage();
    if (s.heading) {
      page().push({ kind: 'heading', text: s.heading });
      left -= UNITS.heading;
    }
    let i = 0;
    do {
      left -= UNITS.header;
      const room = Math.max(1, Math.floor(left));
      let take = Math.min(room, rows.length - i);
      const last = i + take >= rows.length;
      // المجموع يلحق آخر صف في صفحته
      if (last && tail && left - take < tail) take = Math.max(0, take - 1);
      const done = i + take >= rows.length && left - take >= tail;
      page().push({ kind: 'table', section: si, rows: rows.slice(i, i + take), total: done && !!s.total, empty: done && !rows.length && !s.total });
      left -= take + (done ? tail : 0);
      i += take;
      if (!done) newPage();
      else break;
    } while (true);
  });
  return pages;
}
