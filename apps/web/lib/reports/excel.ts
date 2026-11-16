// ملف Excel لتقرير الحلقة/الدورة الشهري على تخطيط نموذج الأكاديمية (D80):
// ورقة من اليمين لليسار، عنوان مدموج، ترويسة بعمودين (B:E و H:L)، ورؤوس جدول، وصفوف بتظليل متناوب.
// الألوان من الهوية البصرية (lib/brand.ts): رؤوس الجدول ذهبية (بدل أصفر النموذج)، والتظليل كحلي فاتح، والنص والحدود كحلية.
// خادم فقط (exceljs).
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { courseCells, footerFields, headerFields, hifzCells, reportTitle, type CircleExport } from './circle-export';

const GOLD: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
const ZEBRA: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
const NAVY = { argb: argb(BRAND.navy) };
const LABEL = { argb: argb(BRAND.goldText) };
const EDGE = { style: 'thin' as const, color: NAVY };
const THIN: Partial<ExcelJS.Borders> = { top: EDGE, left: EDGE, bottom: EDGE, right: EDGE };
const CENTER: Partial<ExcelJS.Alignment> = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
const RIGHT: Partial<ExcelJS.Alignment> = { horizontal: 'right', vertical: 'middle', readingOrder: 'rtl' };

/** يدمج نطاقاً ويكتب فيه، ويطبّق النمط على كل خلاياه (الحدود تظهر على كامل الدمج) */
function put(
  ws: ExcelJS.Worksheet,
  range: string,
  value: ExcelJS.CellValue,
  style: { font?: Partial<ExcelJS.Font>; fill?: ExcelJS.Fill; alignment?: Partial<ExcelJS.Alignment>; border?: Partial<ExcelJS.Borders> } = {},
) {
  const [a, b] = range.split(':');
  if (b && a !== b) ws.mergeCells(range);
  const cells: ExcelJS.Cell[] = [];
  if (b) {
    const s = ws.getCell(a!);
    const e = ws.getCell(b);
    for (let r = Number(s.row); r <= Number(e.row); r++) for (let c = Number(s.col); c <= Number(e.col); c++) cells.push(ws.getCell(r, c));
  } else cells.push(ws.getCell(a!));
  cells[0]!.value = value;
  for (const cell of cells) {
    // كل النصوص كحلية ما لم يُحدَّد غير ذلك (الهوية البصرية)
    cell.font = { color: NAVY, ...style.font };
    if (style.fill) cell.fill = style.fill;
    if (style.alignment) cell.alignment = style.alignment;
    if (style.border) cell.border = style.border;
  }
}

/** حقل ترويسة: التسمية بالذهبي الداكن والقيمة بالكحلي، كما في نسخة PDF */
function field(label: string, value: string): ExcelJS.CellRichTextValue {
  return {
    richText: [
      { text: `${label} : `, font: { bold: true, size: 14, color: LABEL } },
      { text: value, font: { bold: true, size: 14, color: NAVY } },
    ],
  };
}

function header(ws: ExcelJS.Worksheet, d: CircleExport) {
  ws.getRow(1).height = 14.5;
  put(ws, 'A2:L2', reportTitle(d.period), { font: { bold: true, size: 16 }, alignment: CENTER });
  ws.getRow(2).height = 22;
  const { right, left } = headerFields(d);
  const rows = Math.max(right.length, left.length);
  for (let i = 0; i < rows; i++) {
    const r = 3 + i;
    ws.getRow(r).height = 22;
    const R = right[i];
    const L = left[i];
    if (R) put(ws, `B${r}:E${r}`, field(R.label, R.value), { font: { bold: true, size: 14 }, alignment: RIGHT });
    if (L) put(ws, `H${r}:L${r}`, field(L.label, L.value), { font: { bold: true, size: 14 }, alignment: RIGHT });
  }
  return 3 + rows + 1; // صف فاصل ثم الجدول
}

function hifzTable(ws: ExcelJS.Worksheet, d: CircleExport, top: number) {
  const h = { font: { bold: true, size: 13 }, fill: GOLD, alignment: CENTER, border: THIN };
  const a = top;
  const b = top + 1;
  put(ws, `A${a}:A${b}`, 'م', h);
  put(ws, `B${a}:B${b}`, 'اسم الطالب/ـة رباعي', h);
  put(ws, `C${a}:G${a}`, 'الحفظ الجديد', h);
  put(ws, `C${b}:D${b}`, 'من السورة آية رقم', { ...h, font: { bold: true, size: 12 } });
  put(ws, `E${b}:F${b}`, 'إلى السورة آية رقم', { ...h, font: { bold: true, size: 12 } });
  put(ws, `G${b}`, 'عدد الصفحات', { ...h, font: { bold: true, size: 11 } });
  put(ws, `H${a}:H${b}`, 'عدد صفحات المراجعة', { ...h, font: { bold: true, size: 11 } });
  put(ws, `I${a}:J${b}`, 'الحفظ بالكامل', h);
  put(ws, `K${a}:K${b}`, 'عدد أيام الحضور', { ...h, font: { bold: true, size: 11 } });
  put(ws, `L${a}:L${b}`, 'ملاحظات', h);
  put(ws, `M${a}:M${b}`, 'برنامج الطالب', h);
  put(ws, `N${a}:N${b}`, 'أيام الغياب', { ...h, font: { bold: true, size: 11 } });
  ws.getRow(a).height = 24;
  ws.getRow(b).height = 36;

  d.rows.forEach((row, i) => {
    const r = b + 1 + i;
    const c = hifzCells(row);
    const s = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s);
    put(ws, `B${r}`, c.name, { ...s, alignment: { ...CENTER, horizontal: 'right' } });
    put(ws, `C${r}:D${r}`, c.from, s);
    put(ws, `E${r}:F${r}`, c.to, s);
    put(ws, `G${r}`, c.pages, s);
    put(ws, `H${r}`, c.review, s);
    put(ws, `I${r}:J${r}`, c.memorized, s);
    put(ws, `K${r}`, c.attendance, s);
    put(ws, `L${r}`, c.notes, { ...s, font: { size: 11 }, alignment: { ...CENTER, horizontal: 'right' } });
    put(ws, `M${r}`, c.program, { ...s, font: { size: 11, bold: true } });
    put(ws, `N${r}`, c.absence, s);
    ws.getRow(r).height = 24;
  });
  return b + 1 + d.rows.length;
}

function courseTable(ws: ExcelJS.Worksheet, d: CircleExport, top: number) {
  const h = { font: { bold: true, size: 13 }, fill: GOLD, alignment: CENTER, border: THIN };
  put(ws, `A${top}`, 'م', h);
  put(ws, `B${top}`, 'اسم الطالب/ـة رباعي', h);
  put(ws, `C${top}:F${top}`, 'تاريخ الميلاد', h);
  put(ws, `G${top}:I${top}`, 'عدد أيام الحضور', h);
  put(ws, `J${top}:L${top}`, 'عدد أيام الغياب', h);
  ws.getRow(top).height = 30;
  d.rows.forEach((row, i) => {
    const r = top + 1 + i;
    const c = courseCells(row);
    const s = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s);
    put(ws, `B${r}`, c.name, { ...s, alignment: { ...CENTER, horizontal: 'right' } });
    put(ws, `C${r}:F${r}`, c.birth, s);
    put(ws, `G${r}:I${r}`, c.attendance, s);
    put(ws, `J${r}:L${r}`, c.absence, s);
    ws.getRow(r).height = 24;
  });
  return top + 1 + d.rows.length;
}

export function buildCircleWorkbook(d: CircleExport): ExcelJS.Workbook {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'أكاديمية سفراء القرآن';
  wb.created = new Date();
  const ws = wb.addWorksheet('التقرير', {
    views: [{ rightToLeft: true }],
    pageSetup: { paperSize: 9, orientation: 'portrait', fitToPage: true, fitToWidth: 1, fitToHeight: 0, horizontalCentered: true },
  });
  // عروض أعمدة النموذج، مع توسيع الاسم والملاحظات لأسماء رباعية حقيقية
  ws.columns = [
    { width: 4 },
    { width: 30 },
    { width: 9 },
    { width: 4 },
    { width: 9 },
    { width: 4 },
    { width: 8 },
    { width: 9 },
    { width: 8 },
    { width: 9 },
    { width: 8 },
    { width: 24 },
    { width: 16 },
    { width: 9 },
  ];
  const top = header(ws, d);
  const end = d.circle.type === 'course' ? courseTable(ws, d, top) : hifzTable(ws, d, top);
  const foot = footerFields(d);
  foot.forEach((f, i) => {
    const r = end + 1 + i;
    put(ws, `B${r}:L${r}`, field(f.label, f.value), { font: { bold: true, size: 14 }, alignment: RIGHT });
    ws.getRow(r).height = 22;
  });
  return wb;
}
