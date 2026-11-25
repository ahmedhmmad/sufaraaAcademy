// ملف Excel لكشف الدورة (D168، spec/68): ترويسة الكشف، وجدول الطلاب بالعلامة النظرية وتقدير اللجنة، وأعضاء اللجنة للتوقيع، والملاحظات.
// بالهوية البصرية (رأس ذهبي، تظليل كحلي فاتح، حدود كحلية). خادم فقط (exceljs).
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { dmy, directorTitle, phone00, sheetHeading, teacherTitle, type CourseSheet } from './course-sheet';
import { polishWorkbook } from './xlsx-polish';

const NAVY = { argb: argb(BRAND.navy) };
const EDGE = { style: 'thin' as const, color: NAVY };
const THIN: Partial<ExcelJS.Borders> = { top: EDGE, left: EDGE, bottom: EDGE, right: EDGE };
const GOLD: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
const ZEBRA: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
const COLS = 8;

export function buildCourseResultsWorkbook(d: CourseSheet, year = new Date().getFullYear()): ExcelJS.Workbook {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'أكاديمية سفراء القرآن';
  const ws = wb.addWorksheet('الكشف', { views: [{ rightToLeft: true }], pageSetup: { paperSize: 9, orientation: 'portrait', fitToPage: true, fitToWidth: 1, fitToHeight: d.students.length <= 30 ? 1 : 0 } });
  ws.columns = [{ width: 5 }, { width: 32 }, { width: 14 }, { width: 16 }, { width: 18 }, { width: 12 }, { width: 14 }, { width: 22 }];
  const label = { bold: true, color: { argb: argb(BRAND.goldText) } };
  const value = { bold: true, color: NAVY };
  const labelled = (r: number, c1: number, c2: number, k: string, v: string) => {
    ws.mergeCells(r, c1, r, c2);
    const c = ws.getCell(r, c1);
    c.value = { richText: [{ text: `${k} : `, font: label }, { text: v, font: value }] };
    c.alignment = { horizontal: 'right', readingOrder: 'rtl' };
  };

  ws.mergeCells(1, 1, 1, COLS);
  ws.getCell(1, 1).value = sheetHeading(d, year);
  ws.getCell(1, 1).font = { bold: true, size: 16, color: NAVY };
  ws.getCell(1, 1).alignment = { horizontal: 'center' };
  // يمين: بداية الدورة، يسار: نهايتها
  labelled(2, 1, 4, 'تاريخ بداية الدورة', dmy(d.course.start_date) || '—');
  labelled(2, 5, 8, 'تاريخ نهاية الدورة', dmy(d.course.end_date) || '—');
  labelled(3, 1, 4, directorTitle(d.director?.gender), d.director?.name ?? '—');
  labelled(4, 1, 4, teacherTitle(d.teacher?.gender), d.teacher?.name ?? '—');

  const head = 6;
  ['م', 'اسم الطالب', 'تاريخ الميلاد', 'مكان الميلاد', 'رقم الجوال', 'العلامة النظرية', 'التقدير', 'الملاحظات'].forEach((t, i) => {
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
    const vals = [i + 1, s.name, dmy(s.birth_date), s.birth_place ?? '', phone00(s.phone), s.theory_mark ?? '', s.committee_grade ?? '', s.notes ?? ''];
    vals.forEach((v, k) => {
      const c = ws.getCell(r, k + 1);
      c.value = v as ExcelJS.CellValue;
      c.font = { color: NAVY, bold: k === 1 };
      c.border = THIN;
      if (i % 2) c.fill = ZEBRA;
      c.alignment = { horizontal: k === 1 ? 'right' : 'center', vertical: 'middle', readingOrder: 'rtl' };
    });
  });

  // أعضاء اللجنة: أربعة في السطر (عمودان لكل عضو)؛ المسمى والاسم متلاصقان، ثم مسافة للتوقيع
  let r = head + d.students.length + 3;
  ws.mergeCells(r, 1, r, COLS);
  ws.getCell(r, 1).value = { richText: [{ text: 'أعضاء اللجنة :', font: label }] };
  ws.getCell(r, 1).alignment = { horizontal: 'right', readingOrder: 'rtl' };
  r += 1;
  for (let i = 0; i < d.committee.length; i += 4) {
    d.committee.slice(i, i + 4).forEach((m, k) => {
      const c1 = k * 2 + 1;
      ws.mergeCells(r, c1, r, c1 + 1);
      ws.mergeCells(r + 1, c1, r + 1, c1 + 1);
      ws.getCell(r, c1).value = m.title;
      ws.getCell(r, c1).font = { bold: true, color: { argb: argb(BRAND.goldText) } };
      ws.getCell(r + 1, c1).value = m.name;
      ws.getCell(r + 1, c1).font = { bold: true, color: NAVY };
      for (const rr of [r, r + 1]) ws.getCell(rr, c1).alignment = { horizontal: 'center', readingOrder: 'rtl' };
    });
    ws.getRow(r + 2).height = 40; // مساحة التوقيع
    r += 4;
  }
  if (!d.committee.length) r += 2;

  // الملاحظات: نص الدورة إن وُجد، وإلا ثلاثة أسطر فارغة للكتابة
  ws.mergeCells(r, 1, r, COLS);
  ws.getCell(r, 1).value = { richText: [{ text: 'الملاحظات :', font: label }] };
  ws.getCell(r, 1).alignment = { horizontal: 'right', readingOrder: 'rtl' };
  const lines = d.course.committee_notes ? d.course.committee_notes.split('\n').slice(0, 3) : [];
  for (let i = 1; i <= 3; i++) {
    ws.mergeCells(r + i, 1, r + i, COLS);
    const c = ws.getCell(r + i, 1);
    c.value = lines[i - 1] ?? '';
    c.font = { color: NAVY };
    c.alignment = { horizontal: 'right', readingOrder: 'rtl', wrapText: true };
    ws.getRow(r + i).height = 28;
  }
  return polishWorkbook(wb);
}
