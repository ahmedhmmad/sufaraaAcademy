import { describe, expect, it } from 'vitest';
import { DEFAULT_BANDS } from './grade-bands';
import { buildProgramExamCandidates, gradeFromBands, parseMark, submissionSummary } from './program-exam';

describe('التقدير من قالب البرنامج (يطابق compute_exam_result)', () => {
  it('أعلى حد أدنى لا يتجاوز الدرجة', () => {
    expect(gradeFromBands(95, DEFAULT_BANDS, 60)).toEqual({ total: 95, grade: 'ممتاز', passed: true });
    expect(gradeFromBands(90, DEFAULT_BANDS, 60).grade).toBe('ممتاز');
    expect(gradeFromBands(89.99, DEFAULT_BANDS, 60).grade).toBe('جيد جداً');
    expect(gradeFromBands(0, DEFAULT_BANDS, 60)).toEqual({ total: 0, grade: 'راسب', passed: false });
  });
  it('النجاح عند درجة النجاح فما فوق، والتقريب إلى خانتين', () => {
    expect(gradeFromBands(60, DEFAULT_BANDS, 60).passed).toBe(true);
    expect(gradeFromBands(59.994, DEFAULT_BANDS, 60)).toMatchObject({ total: 59.99, passed: false });
  });
  it('الترتيب في القائمة لا يغيّر النتيجة', () => {
    expect(gradeFromBands(75, [...DEFAULT_BANDS].reverse(), 60).grade).toBe('جيد');
  });
});

describe('قراءة الدرجة', () => {
  it('تقبل 0..100 فقط وتقبل الأرقام العربية', () => {
    expect(parseMark('85')).toBe(85);
    expect(parseMark(' 72.5 ')).toBe(72.5);
    expect(parseMark('٩٠')).toBe(90);
    expect(parseMark('')).toBeNull();
    expect(parseMark('101')).toBeNull();
    expect(parseMark('-1')).toBeNull();
    expect(parseMark('abc')).toBeNull();
  });
});

describe('مختبَرو اختبار البرنامج', () => {
  const rows = [
    { student_id: 'a', program: 'p1', next: 'p2' },
    { student_id: 'b', program: 'p1', next: 'p2' },
  ];
  it('يشترط اختيار طالب وبرنامجاً تالياً مخالفاً', () => {
    expect(buildProgramExamCandidates(rows, [])).toMatchObject({ error: expect.any(String) });
    expect(buildProgramExamCandidates(rows, ['a'])).toEqual({ candidates: [{ student_id: 'a', next_program: 'p2' }] });
    expect(buildProgramExamCandidates([{ ...rows[0]!, next: '' }], ['a'])).toMatchObject({ error: expect.any(String) });
    expect(buildProgramExamCandidates([{ ...rows[0]!, next: 'p1' }], ['a'])).toMatchObject({ error: expect.any(String) });
  });
  it('يرفض اختلاط البرامج', () => {
    expect(buildProgramExamCandidates([rows[0]!, { student_id: 'c', program: 'p3', next: 'p2' }], ['a', 'c'])).toMatchObject({ error: expect.any(String) });
  });
});

describe('ملخص إرسال الكشف', () => {
  it('يفصل الناجحين والراسبين وغير المرصودين', () => {
    const s = submissionSummary([
      { name: 'أ', result: { passed: true } },
      { name: 'ب', result: { passed: false } },
      { name: 'ج', result: null },
    ]);
    expect(s).toEqual({ passed: ['أ'], failed: ['ب'], missing: ['ج'] });
  });
});
