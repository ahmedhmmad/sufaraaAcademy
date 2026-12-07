import { describe, expect, it } from 'vitest';
import ExcelJS from 'exceljs';
import { buildCourseResultsWorkbook } from './course-results-xlsx';
import { directorTitle, dmy, phone00, sheetHeading, studentsWord, teacherTitle, type CourseSheet } from './course-sheet';

const sheet: CourseSheet = {
  course: { id: 'c', circle_id: 'x', title: 'دورة أحكام التجويد', start_date: '2026-02-25', end_date: '2026-06-01', gender: 'f', committee_notes: null, stopped_at: null, pass_mark: 60 },
  center: 'مركز',
  director: { name: 'مدير', gender: 'f' },
  teacher: { name: 'معلم', gender: 'm' },
  students: [{ id: 's', name: 'سمر', birth_date: '1974-03-18', birth_place: 'غزة', phone: '+970599329654', theory_mark: 95, exam_date: '2026-11-29', passed: true, enrolled: false, committee_grade: 'ممتاز', notes: null }],
  committee: [{ title: 'رئيس اللجنة', name: 'فلان' }],
  can: { grade: true, reopen: false },
};

describe('course sheet helpers', () => {
  it('formats by gender, phone and date', () => {
    expect(studentsWord('f')).toBe('طالبات');
    expect(studentsWord('m')).toBe('طلاب');
    expect(directorTitle('f')).toBe('مديرة المركز');
    expect(teacherTitle('m')).toBe('مدرِّس الدورة');
    expect(phone00('+970599329654')).toBe('00970599329654');
    expect(dmy('1974-03-18')).toBe('18/03/1974');
    expect(sheetHeading(sheet, 2026)).toBe('كشف بأسماء طالبات دورة أحكام التجويد لعام 2026م');
  });

  it('builds the workbook with the required columns and the grade as typed', async () => {
    const wb = buildCourseResultsWorkbook(sheet, 2026);
    const ws = wb.getWorksheet('الكشف')!;
    const head = ws.getRow(6).values as ExcelJS.CellValue[];
    expect(head.slice(1)).toEqual(['م', 'اسم الطالب', 'تاريخ الميلاد', 'مكان الميلاد', 'رقم الجوال', 'درجة الاختبار', 'النتيجة', 'التقدير', 'الملاحظات']);
    const row = ws.getRow(7).values as ExcelJS.CellValue[];
    expect(row.slice(1, 9)).toEqual([1, 'سمر', '18/03/1974', 'غزة', '00970599329654', 95, 'ناجح', 'ممتاز']);
  });
});
