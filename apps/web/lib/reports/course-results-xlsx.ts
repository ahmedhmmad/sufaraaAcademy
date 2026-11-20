// ملف Excel لنتائج الدورة (4C): الطلاب × المكوّنات والمجموع والتقدير والحالة، بالهوية البصرية (رأس ذهبي، تظليل كحلي فاتح، حدود كحلية).
// خادم فقط (exceljs).
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { polishWorkbook } from './xlsx-polish';

export interface CourseResultsExport {
  course: { title: string; pass_mark: number; results_status: string; results_approved_at: string | null };
  center: string;
  approved_by: string;
  assessments: { id: string; title: string; weight: number; max_score: number }[];
  students: { id: string; name: string; grades: Record<string, number>; final_score: number | null; grade: string | null; passed: boolean | null }[];
}

const NAVY = { argb: argb(BRAND.navy) };
const EDGE = { style: 'thin' as const, color: NAVY };
const THIN: Partial<ExcelJS.Borders> = { top: EDGE, left: EDGE, bottom: EDGE, right: EDGE };
const GOLD: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
const ZEBRA: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
const STATUS: Record<string, string> = { open: 'الرصد مفتوح', in_review: 'قيد الاعتماد', approved: 'معتمدة' };

export function buildCourseResultsWorkbook(d: CourseResultsExport): ExcelJS.Workbook {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'أكاديمية سفراء القرآن';
  const ws = wb.addWorksheet('النتائج', { views: [{ rightToLeft: true }], pageSetup: { paperSize: 9, orientation: 'portrait', fitToPage: true, fitToWidth: 1, fitToHeight: 0 } });
  const cols = 2 + d.assessments.length + 3;
  ws.columns = [{ width: 5 }, { width: 32 }, ...d.assessments.map(() => ({ width: 12 })), { width: 10 }, { width: 12 }, { width: 9 }];
  const label = { bold: true, color: { argb: argb(BRAND.goldText) } };
  const value = { bold: true, color: NAVY };
  ws.mergeCells(1, 1, 1, cols);
  ws.getCell(1, 1).value = `نتائج الدورة: ${d.course.title}`;
  ws.getCell(1, 1).font = { bold: true, size: 16, color: NAVY };
  ws.getCell(1, 1).alignment = { horizontal: 'center' };
  const info: [string, string][] = [
    ['المركز', d.center],
    ['درجة النجاح', String(d.course.pass_mark)],
    ['الحالة', STATUS[d.course.results_status] ?? d.course.results_status],
    ...(d.approved_by ? ([['معتمد من', d.approved_by]] as [string, string][]) : []),
  ];
  info.forEach(([k, v], i) => {
    ws.mergeCells(2 + i, 1, 2 + i, cols);
    ws.getCell(2 + i, 1).value = { richText: [{ text: `${k} : `, font: label }, { text: v, font: value }] };
    ws.getCell(2 + i, 1).alignment = { horizontal: 'right', readingOrder: 'rtl' };
  });
  const head = 3 + info.length;
  const titles = ['م', 'اسم الطالب', ...d.assessments.map((a) => `${a.title} (من ${a.max_score})`), 'المجموع', 'التقدير', 'النتيجة'];
  titles.forEach((t, i) => {
    const c = ws.getCell(head, i + 1);
    c.value = t;
    c.fill = GOLD;
    c.font = { bold: true, color: NAVY };
    c.border = THIN;
    c.alignment = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
  });
  ws.getRow(head).height = 30;
  d.students.forEach((s, i) => {
    const r = head + 1 + i;
    const vals = [i + 1, s.name, ...d.assessments.map((a) => s.grades[a.id] ?? ''), s.final_score ?? '', s.grade ?? '', s.passed === null ? '' : s.passed ? 'ناجح' : 'راسب'];
    vals.forEach((v, k) => {
      const c = ws.getCell(r, k + 1);
      c.value = v as ExcelJS.CellValue;
      c.font = { color: NAVY, bold: k === 1 };
      c.border = THIN;
      if (i % 2) c.fill = ZEBRA;
      c.alignment = { horizontal: k === 1 ? 'right' : 'center', vertical: 'middle', readingOrder: 'rtl' };
    });
  });
  return polishWorkbook(wb);
}
