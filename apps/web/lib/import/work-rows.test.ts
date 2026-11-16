import { describe, expect, it } from 'vitest';
import { convertWorkRows } from './work-rows';

describe('convertWorkRows: أعمال الطلاب', () => {
  it('يحوّل الصف الصالح (النوع بالعربية والصفحات إلى أرباع)', () => {
    const { rows, issues } = convertWorkRows('student_work', [{ rowNumber: 2, cells: ['Ahmad.K23', 'حلقة الفاتحة', '2026-10-20', 'حفظ جديد', '1.5', 'ممتاز'] }]);
    expect(issues).toEqual([]);
    expect(rows[0]).toEqual({ row: 2, username: 'ahmad.k23', circle: 'حلقة الفاتحة', work_date: '2026-10-20', kind: 'new_memorization', quarters: 6, note: 'ممتاز' });
  });

  it('يجمع أخطاء الشكل لكل صف', () => {
    const { rows, issues } = convertWorkRows('student_work', [
      { rowNumber: 2, cells: ['', 'ح', '20/10/2026', 'شيء', '-1', ''] },
      { rowNumber: 3, cells: ['s.one', 'ح', '2026-10-20', 'مراجعة', '2', ''] },
    ]);
    expect(rows).toHaveLength(1);
    expect(issues).toHaveLength(1);
    expect(issues[0]!.rowNumber).toBe(2);
    expect(issues[0]!.messages).toHaveLength(4);
  });
});

describe('convertWorkRows: حضور المعلمين', () => {
  it('يحوّل الحالات العربية ويرفض غيرها', () => {
    const { rows, issues } = convertWorkRows('teacher_attendance', [
      { rowNumber: 2, cells: ['teach.one', '2026-10-20', 'معذور'] },
      { rowNumber: 3, cells: ['teach.one', '2026-10-21', 'مريض'] },
    ]);
    expect(rows).toEqual([{ row: 2, username: 'teach.one', work_date: '2026-10-20', status: 'excused' }]);
    expect(issues[0]!.rowNumber).toBe(3);
  });
});

describe('ملخص التقرير الشهري (D108)', () => {
  const raw = (cells: string[], rowNumber = 2) => ({ rowNumber, cells });
  it('صف صالح: الشهر يصير أول الشهر، والعدد رقماً، والفارغ null', () => {
    const { rows, issues } = convertWorkRows('monthly_summary', [raw(['التأهيلية', '2026-04', 'الدرس 1 إلى 5', '٦']), raw(['التأهيلية', '2026-05-01', '', '4'], 3)]);
    expect(issues).toEqual([]);
    expect(rows[0]).toEqual({ row: 2, circle: 'التأهيلية', period: '2026-04-01', lessons_done: 'الدرس 1 إلى 5', meetings_count: 6 });
    expect(rows[1]).toMatchObject({ period: '2026-05-01', lessons_done: null, meetings_count: 4 });
  });
  it('أخطاء الشكل: شهر خاطئ، وعدد خارج 0..31، وصف بلا قيمة', () => {
    const { rows, issues } = convertWorkRows('monthly_summary', [raw(['', '2026-13', 'x', '']), raw(['ح', '2026-04', '', '40'], 3), raw(['ح', '2026-04', '', ''], 4), raw(['ح', '2026-04', 'x', '2.5'], 5)]);
    expect(rows).toEqual([]);
    expect(issues.map((i) => i.rowNumber)).toEqual([2, 3, 4, 5]);
  });
});
