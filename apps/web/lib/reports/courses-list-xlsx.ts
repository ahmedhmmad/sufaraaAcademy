// كشف الدورات القائمة وكشف حلقات التحفيظ القائمة (D112): ملف Excel ونسخة PDF بهوية الأكاديمية — عنوان، ورأس ذهبي
// بنص كحلي غامق، وصفوف بتظليل كحلي فاتح متناوب، وحدود كحلية رفيعة. منطق مشترك بين النوعين، والفرق في التسميات.
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { DELIVERY_MODE } from '@/lib/labels';
import { polishWorkbook } from './xlsx-polish';

export type ListKind = 'course' | 'hifz';

export interface CourseListRow {
  center: string;
  /** كود الدورة في الكتالوج (D114) */
  code?: string | null;
  course: string;
  teacher: string | null;
  start_date: string | null;
  end_date: string | null;
  students: number;
  delivery_mode: string | null;
}

export const LIST_TEXT: Record<ListKind, { title: string; headers: string[]; unit: string; file: string }> = {
  course: {
    title: 'كشف الدورات القائمة',
    headers: ['م', 'المعلم/ـة', 'المركز', 'الدورة', 'تاريخ بداية\nالدورة', 'تاريخ متوقع\nلنهاية الدورة', 'عدد\nالطلبة', 'نظام\nالدورة'],
    unit: 'دورة',
    file: 'كشف-الدورات-القائمة',
  },
  hifz: {
    title: 'كشف حلقات التحفيظ القائمة',
    headers: ['م', 'المحفظ/ـة', 'المركز', 'الحلقة', 'تاريخ بداية\nالحلقة', 'تاريخ متوقع\nلنهاية الحلقة', 'عدد\nالطلبة', 'نظام\nالحلقة'],
    unit: 'حلقة',
    file: 'كشف-حلقات-التحفيظ-القائمة',
  },
};
// الرؤوس الطويلة على سطرين بطلب المالك 2026-11-20، فيتسع المكان لخط أكبر
export const COURSE_LIST_HEADERS = LIST_TEXT.course.headers;

const DASH = '—';
/** 2026-10-05 ← 2026/10/05 (لا ينقلب في سطر عربي) */
export const listDate = (d: string | null) => (d ? d.slice(0, 10).replace(/-/g, '/') : DASH);
/** النظام كما في الكشف: وجاهي أو إلكتروني */
export function deliveryLabel(mode: string | null): string {
  if (mode === 'online') return 'إلكتروني';
  if (mode === 'hybrid') return 'وجاهي وإلكتروني';
  return mode ? (DELIVERY_MODE[mode]?.label ?? mode) : DASH;
}

/** صفوف العرض: مرتبة بالمركز ثم الاسم */
export function courseListCells(rows: CourseListRow[]): (string | number)[][] {
  return [...rows]
    .sort((a, b) => a.center.localeCompare(b.center, 'ar') || a.course.localeCompare(b.course, 'ar'))
    .map((r, i) => [i + 1, r.teacher ?? DASH, r.center, r.course, listDate(r.start_date), listDate(r.end_date), r.students, deliveryLabel(r.delivery_mode)]);
}

export function buildCoursesListWorkbook(rows: CourseListRow[], asOf: string, kind: ListKind = 'course'): ExcelJS.Workbook {
  const t = LIST_TEXT[kind];
  const navy = { argb: argb(BRAND.navy) };
  const edge = { style: 'thin' as const, color: navy };
  const border: Partial<ExcelJS.Borders> = { top: edge, left: edge, bottom: edge, right: edge };
  const center: Partial<ExcelJS.Alignment> = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };

  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet(t.title.replace('كشف ', ''), { views: [{ rightToLeft: true }], pageSetup: { paperSize: 9, orientation: 'landscape', fitToPage: true, fitToWidth: 1, fitToHeight: 0 } });
  ws.columns = [6, 24, 22, 34, 16, 18, 11, 16].map((width) => ({ width }));

  ws.mergeCells('A1:H1');
  const title = ws.getCell('A1');
  title.value = t.title;
  title.font = { bold: true, size: 16, color: navy };
  title.alignment = center;
  ws.getRow(1).height = 26;
  ws.mergeCells('A2:H2');
  const sub = ws.getCell('A2');
  sub.value = { richText: [{ text: 'بتاريخ : ', font: { bold: true, color: { argb: argb(BRAND.goldText) } } }, { text: listDate(asOf), font: { bold: true, color: navy } }] };
  sub.alignment = center;

  const head = ws.getRow(4);
  head.values = t.headers;
  head.height = 32;
  head.eachCell((c) => {
    c.font = { bold: true, size: 12, color: navy };
    c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
    c.alignment = center;
    c.border = border;
  });

  courseListCells(rows).forEach((vals, i) => {
    const row = ws.getRow(5 + i);
    row.values = vals;
    row.height = 22;
    row.eachCell({ includeEmpty: true }, (c, col) => {
      if (col > t.headers.length) return;
      c.font = { bold: col === 4, color: navy };
      c.alignment = col === 2 || col === 3 || col === 4 ? { ...center, horizontal: 'right' } : center;
      c.border = border;
      if (i % 2 === 1) c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
    });
  });

  const totalRow = ws.getRow(5 + rows.length);
  ws.mergeCells(`A${totalRow.number}:F${totalRow.number}`);
  totalRow.getCell(1).value = `المجموع: ${rows.length} ${t.unit}`;
  totalRow.getCell(7).value = rows.reduce((n, r) => n + r.students, 0);
  for (const col of [1, 7]) {
    const c = totalRow.getCell(col);
    c.font = { bold: true, color: navy };
    c.alignment = center;
    c.border = border;
    c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.goldSoft) } };
  }
  ws.views = [{ rightToLeft: true, state: 'frozen', ySplit: 4 }];
  return polishWorkbook(wb);
}
