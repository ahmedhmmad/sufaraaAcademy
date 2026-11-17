import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import { buildCoursesListWorkbook, COURSE_LIST_HEADERS, courseListCells, deliveryLabel } from './courses-list-xlsx';

const rows = [
  { center: 'مركز ب', course: 'التجويد', teacher: 'سماهر', start_date: '2026-04-12', end_date: '2026-12-31', students: 19, delivery_mode: 'in_person' },
  { center: 'مركز أ', course: 'القراءة العربية', teacher: null, start_date: null, end_date: null, students: 6, delivery_mode: 'online' },
];

describe('كشف الدورات القائمة (D112)', () => {
  it('نظام الدورة: وجاهي أو إلكتروني', () => {
    expect(deliveryLabel('in_person')).toBe('وجاهي');
    expect(deliveryLabel('online')).toBe('إلكتروني');
    expect(deliveryLabel(null)).toBe('—');
  });
  it('الصفوف مرتبة بالمركز، والتواريخ بصيغة لا تنقلب، والفارغ شرطة', () => {
    const c = courseListCells(rows);
    expect(c[0]).toEqual([1, '—', 'مركز أ', 'القراءة العربية', '—', '—', '—', 6, 'إلكتروني']);
    expect(c[1]).toEqual([2, '—', 'مركز ب', 'التجويد', 'سماهر', '2026/04/12', '2026/12/31', 19, 'وجاهي']);
  });
  it('الملف: الرؤوس كما طُلبت، والمجموع', async () => {
    const buf = await buildCoursesListWorkbook(rows, '2026-11-17').xlsx.writeBuffer();
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load(buf);
    const ws = wb.worksheets[0]!;
    expect((ws.getRow(4).values as unknown[]).slice(1)).toEqual(COURSE_LIST_HEADERS);
    expect(ws.getRow(7).getCell(8).value).toBe(25);
  });
});
