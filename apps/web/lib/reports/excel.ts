// ملف Excel لتقرير الحلقة/الدورة الشهري على تخطيط نموذج الأكاديمية (D80):
// ورقة من اليمين لليسار، عنوان مدموج، ترويسة بعمودين (B:E و H:L)، ورؤوس جدول، وصفوف بتظليل متناوب.
// الألوان من الهوية البصرية (lib/brand.ts): رؤوس الجدول ذهبية (بدل أصفر النموذج)، والتظليل كحلي فاتح، والنص والحدود كحلية.
// خادم فقط (exceljs).
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { activityCells, courseCells, courseHasBook, footerFields, headerFields, hifzCells, honoreeRows, sheetWorkingDays, membershipFields, reportTitle, type CircleExport } from './circle-export';
import { polishWorkbook } from './xlsx-polish';
import { slashDay } from '@/lib/activities';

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
  const lastCol = d.circle.type === 'course' ? 'L' : 'M';
  const leftFrom = d.circle.type === 'course' ? 'H' : 'I';
  put(ws, `A2:${lastCol}2`, reportTitle(d.period), { font: { bold: true, size: 16 }, alignment: CENTER });
  ws.getRow(2).height = 22;
  const { right, left } = headerFields(d);
  const rows = Math.max(right.length, left.length);
  for (let i = 0; i < rows; i++) {
    const r = 3 + i;
    ws.getRow(r).height = 22;
    const R = right[i];
    const L = left[i];
    if (R) put(ws, `B${r}:E${r}`, field(R.label, R.value), { font: { bold: true, size: 14 }, alignment: RIGHT });
    if (L) put(ws, `${leftFrom}${r}:${lastCol}${r}`, field(L.label, L.value), { font: { bold: true, size: 14 }, alignment: RIGHT });
  }
  return 3 + rows + 1; // صف فاصل ثم الجدول
}

function hifzTable(ws: ExcelJS.Worksheet, d: CircleExport, top: number) {
  const h = { font: { bold: true, size: 12 }, fill: GOLD, alignment: { ...CENTER, wrapText: true }, border: THIN };
  const small = { ...h, font: { bold: true, size: 10 } };
  const a = top;
  const b = top + 1;
  put(ws, `A${a}:A${b}`, 'م', h);
  put(ws, `B${a}:B${b}`, 'اسم الطالب/ـة رباعي', h);
  put(ws, `C${a}:C${b}`, 'برنامج الطالب', small);
  put(ws, `D${a}:H${a}`, 'الحفظ الجديد', h);
  put(ws, `D${b}:E${b}`, 'من السورة آية رقم', small);
  put(ws, `F${b}:G${b}`, 'إلى السورة آية رقم', small);
  put(ws, `H${b}`, 'عدد الصفحات', small);
  put(ws, `I${a}:I${b}`, 'عدد صفحات المراجعة', small);
  put(ws, `J${a}:K${b}`, 'الحفظ بالكامل', h);
  put(ws, `L${a}:L${b}`, 'عدد أيام الحضور', small);
  put(ws, `M${a}:M${b}`, 'ملاحظات', h);
  ws.getRow(a).height = 26;
  ws.getRow(b).height = 44;

  d.rows.forEach((row, i) => {
    const r = b + 1 + i;
    const c = hifzCells(row, sheetWorkingDays(d));
    const s2 = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s2);
    put(ws, `B${r}`, c.name, { ...s2, alignment: { ...CENTER, horizontal: 'right' } });
    put(ws, `C${r}`, c.program, { ...s2, font: { size: 10, bold: true } });
    put(ws, `D${r}:E${r}`, c.from, s2);
    put(ws, `F${r}:G${r}`, c.to, s2);
    put(ws, `H${r}`, c.pages, s2);
    put(ws, `I${r}`, c.review, s2);
    put(ws, `J${r}:K${r}`, c.memorized, s2);
    put(ws, `L${r}`, c.attendance, s2);
    put(ws, `M${r}`, c.notes, { ...s2, font: { size: 11 }, alignment: { ...CENTER, horizontal: 'right', wrapText: true } });
    ws.getRow(r).height = 24;
  });
  return b + 1 + d.rows.length;
}

function courseTable(ws: ExcelJS.Worksheet, d: CircleExport, top: number) {
  if (courseHasBook(d)) return courseBookTable(ws, d, top);
  const h = { font: { bold: true, size: 13 }, fill: GOLD, alignment: CENTER, border: THIN };
  put(ws, `A${top}`, 'م', h);
  put(ws, `B${top}`, 'اسم الطالب/ـة رباعي', h);
  put(ws, `C${top}:F${top}`, 'تاريخ الميلاد', h);
  put(ws, `G${top}:H${top}`, 'عدد أيام الحضور', h);
  put(ws, `I${top}:J${top}`, 'عدد أيام الغياب', h);
  put(ws, `K${top}:L${top}`, 'سورة القراءة الحالية', h);
  ws.getRow(top).height = 30;
  d.rows.forEach((row, i) => {
    const r = top + 1 + i;
    const c = courseCells(row);
    const s = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s);
    put(ws, `B${r}`, c.name, { ...s, alignment: { ...CENTER, horizontal: 'right' } });
    put(ws, `C${r}:F${r}`, c.birth, s);
    put(ws, `G${r}:H${r}`, c.attendance, s);
    put(ws, `I${r}:J${r}`, c.absence, s);
    put(ws, `K${r}:L${r}`, c.surah, s);
    ws.getRow(r).height = 24;
  });
  return top + 1 + d.rows.length;
}

/** دورة بكتاب معتمد (D142): الحضور والغياب وصفحات الشهر من الكتاب ونسبة الإنجاز */
function courseBookTable(ws: ExcelJS.Worksheet, d: CircleExport, top: number) {
  const h = { font: { bold: true, size: 13 }, fill: GOLD, alignment: CENTER, border: THIN };
  put(ws, `A${top}`, 'م', h);
  put(ws, `B${top}`, 'اسم الطالب/ـة رباعي', h);
  put(ws, `C${top}:D${top}`, 'تاريخ الميلاد', h);
  put(ws, `E${top}:F${top}`, 'عدد أيام\nالحضور', h);
  put(ws, `G${top}:H${top}`, 'عدد أيام\nالغياب', h);
  put(ws, `I${top}:J${top}`, 'صفحات الشهر\nمن الكتاب', h);
  put(ws, `K${top}:L${top}`, 'نسبة إنجاز\nالكتاب', h);
  ws.getRow(top).height = 30;
  d.rows.forEach((row, i) => {
    const r = top + 1 + i;
    const c = courseCells(row);
    const s = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s);
    put(ws, `B${r}`, c.name, { ...s, alignment: { ...CENTER, horizontal: 'right' } });
    put(ws, `C${r}:D${r}`, c.birth, s);
    put(ws, `E${r}:F${r}`, c.attendance, s);
    put(ws, `G${r}:H${r}`, c.absence, s);
    put(ws, `I${r}:J${r}`, c.pages, s);
    put(ws, `K${r}:L${r}`, c.percent, s);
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
    { width: 4 }, { width: 30 }, { width: 11 }, { width: 9 }, { width: 5 }, { width: 9 }, { width: 5 },
    { width: 9 }, { width: 10 }, { width: 8 }, { width: 10 }, { width: 9 }, { width: 24 },
  ];
  const top = header(ws, d);
  const end = d.circle.type === 'course' ? courseTable(ws, d, top) : hifzTable(ws, d, top);
  // أحوال الطلاب وتشكّل الحلقة (D189) تحت الجدول مباشرة، ثم الترويسة السفلية
  const notes = membershipFields(d);
  notes.forEach((f, i) => {
    const r = end + 1 + i;
    put(ws, `A${r}:${d.circle.type === 'course' ? 'L' : 'M'}${r}`, field(f.label, f.value), { font: { bold: true, size: 14 }, alignment: { ...RIGHT, wrapText: true } });
    // سطر ثانٍ إن طال النص عن عرض الجدول تقريباً
    ws.getRow(r).height = f.value.length > 90 ? 44 : 22;
  });
  const afterNotes = end + notes.length;
  const foot = footerFields(d);
  foot.forEach((f, i) => {
    const r = afterNotes + 1 + i;
    put(ws, `B${r}:${d.circle.type === 'course' ? 'L' : 'M'}${r}`, field(f.label, f.value), { font: { bold: true, size: 14 }, alignment: RIGHT });
    ws.getRow(r).height = 22;
  });
  activitiesTable(ws, d, afterNotes + foot.length + 2);
  dayActivitiesTable(ws, d, (ws.lastRow?.number ?? afterNotes + foot.length) + 2);
  return polishWorkbook(wb);
}

/** D246: «ملخص أنشطة الشهر» آخر التقرير: نشاط الحلقة مرة واحدة «الحلقة كلها»، ونشاط الطالب وحده باسمه */
function dayActivitiesTable(ws: ExcelJS.Worksheet, d: CircleExport, top: number) {
  const list = d.dayActivities ?? [];
  if (!list.length) return;
  const last = d.circle.type === 'course' ? 'L' : 'M';
  const h = { font: { bold: true, size: 13 }, fill: GOLD, alignment: CENTER, border: THIN };
  let r = top;
  put(ws, `A${r}:${last}${r}`, 'ملخص أنشطة الشهر', { font: { bold: true, size: 14 }, alignment: RIGHT });
  ws.getRow(r).height = 22;
  r += 1;
  put(ws, `A${r}`, 'م', h);
  put(ws, `B${r}:E${r}`, 'النشاط', h);
  put(ws, `F${r}:H${r}`, 'التاريخ', h);
  put(ws, `I${r}:${last}${r}`, 'من شهده', h);
  ws.getRow(r).height = 26;
  list.forEach((a, i) => {
    r += 1;
    const s = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s);
    put(ws, `B${r}:E${r}`, a.text, s);
    put(ws, `F${r}:H${r}`, slashDay(a.date), s);
    put(ws, `I${r}:${last}${r}`, a.who, s);
    ws.getRow(r).height = 24;
  });
}

/** قسم «الأنشطة والفعاليات» ثم «المكرَّمون» بعد الترويسة السفلية (D141)؛ لا شيء إن لم تكن فعاليات في الشهر */
function activitiesTable(ws: ExcelJS.Worksheet, d: CircleExport, top: number) {
  const list = d.activities ?? [];
  if (!list.length) return;
  const last = d.circle.type === 'course' ? 'L' : 'M';
  const h = { font: { bold: true, size: 13 }, fill: GOLD, alignment: CENTER, border: THIN };
  const title = { font: { bold: true, size: 14 }, alignment: RIGHT };
  let r = top;
  put(ws, `A${r}:${last}${r}`, 'الأنشطة والفعاليات', title);
  ws.getRow(r).height = 22;
  r += 1;
  put(ws, `A${r}`, 'م', h);
  put(ws, `B${r}`, 'الفعالية', h);
  put(ws, `C${r}:E${r}`, 'التاريخ', h);
  put(ws, `F${r}:H${r}`, 'النوع', h);
  put(ws, `I${r}:J${r}`, 'الحضور', h);
  put(ws, `K${r}:${last}${r}`, 'ملاحظة التنفيذ', h);
  ws.getRow(r).height = 26;
  list.forEach((a, i) => {
    r += 1;
    const c = activityCells(a, 60);
    const s = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s);
    put(ws, `B${r}`, c.title, s);
    put(ws, `C${r}:E${r}`, c.date, s);
    put(ws, `F${r}:H${r}`, c.kind, s);
    put(ws, `I${r}:J${r}`, c.attendees, s);
    put(ws, `K${r}:${last}${r}`, c.note, s);
    ws.getRow(r).height = 24;
  });
  const honorees = honoreeRows(list);
  if (!honorees.length) return;
  r += 2;
  put(ws, `A${r}:${last}${r}`, 'المكرَّمون', title);
  ws.getRow(r).height = 22;
  r += 1;
  put(ws, `A${r}`, 'م', h);
  put(ws, `B${r}`, 'اسم الطالب/ـة', h);
  put(ws, `C${r}:H${r}`, 'سبب التكريم', h);
  put(ws, `I${r}:${last}${r}`, 'الفعالية', h);
  ws.getRow(r).height = 26;
  honorees.forEach((x, i) => {
    r += 1;
    const s = { font: { bold: true, size: 12 }, alignment: CENTER, border: THIN, ...(i % 2 === 1 ? { fill: ZEBRA } : {}) };
    put(ws, `A${r}`, i + 1, s);
    put(ws, `B${r}`, x.name, s);
    put(ws, `C${r}:H${r}`, x.reason, s);
    put(ws, `I${r}:${last}${r}`, x.activity, s);
    ws.getRow(r).height = 24;
  });
}
