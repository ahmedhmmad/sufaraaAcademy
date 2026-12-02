import { describe, expect, it } from 'vitest';
import { courseCells, hifzCells, marksLegend, membershipFields, memberMark, movementLine, nameWithMark, moversLine, type CircleExportRow, type Movement } from './circle-export';

const row = (name: string, membership: CircleExportRow['membership']): CircleExportRow => ({
  student_id: name, name, birth_date: null, new_quarters: 0, review_quarters: 0, from_idx: null, to_idx: null,
  memorized_juz: null, completed_quran: false, attendance_days: 0, absence_days: 0, notes: null, program: 'hifz', membership,
});
const mv: Movement = { start: 12, new: 2, from_circle: 1, from_center: 0, returning: 1, transferred: 1, left: 0, end: 15, prev: 11, retained: 10, studied_elsewhere: 3 };

describe('علامات أحوال الطلاب (D189)', () => {
  it('المستمر والقديم الذي بدأ هنا بلا رمز، والدخول ثم الخروج', () => {
    expect(memberMark(row('أ', { in: 'continuing', from: null, out: null, to: null }))).toBe('');
    expect(memberMark(row('أ', { in: 'joined', from: null, out: null, to: null }))).toBe('');
    expect(memberMark(row('أ', { in: 'new', from: null, out: 'transferred', to: 'حلقة ي' }))).toBe('★▼');
    expect(memberMark(row('أ', null))).toBe('');
  });
  it('الرمز بعد الاسم في خلايا التحفيظ والدورة (Excel و PDF وسجل المتابعة)', () => {
    const r = row('محمد علي', { in: 'from_center', from: 'مركز ب', out: null, to: null });
    expect(hifzCells(r).name).toBe('محمد علي ◆');
    expect(courseCells(r).name).toBe('محمد علي ◆');
  });
  it('مفتاح الرموز بالمستعمل فقط', () => {
    const d = { rows: [row('أ', { in: 'new', from: null, out: null, to: null }), row('ب', { in: 'continuing', from: null, out: 'left', to: null })] };
    expect(marksLegend(d)).toBe('★ جديد في الأكاديمية · ✕ انقطع عنها');
    expect(marksLegend({ rows: [row('أ', { in: 'continuing', from: null, out: null, to: null })] })).toBe('');
  });
  it('سطر التشكّل يحذف الأصفار ويحسب الثبات', () => {
    expect(movementLine({ movement: mv })).toBe(
      'في أول الشهر 12 · جدد 2 · منتقلون من حلقات المركز 1 · عائدون 1 · انتقلوا منها 1 · في آخر الشهر 15 · الثبات 91% (10 من 11) · سبق لهم الدراسة في حلقات أخرى 3',
    );
    expect(movementLine({ movement: null })).toBeNull();
  });
  it('المنتقلون من أين وإلى أين، والأسطر الفارغة لا تظهر', () => {
    const d = { rows: [row('أ', { in: 'from_circle', from: 'حلقة ي', out: null, to: null }), row('ب', { in: 'continuing', from: null, out: 'transferred', to: 'مركز ب' })], movement: null };
    expect(moversLine(d)).toBe('أ من حلقة ي · ب إلى مركز ب');
    expect(membershipFields(d).map((f) => f.label)).toEqual(['مفتاح الرموز', 'المنتقلون']);
  });
});

describe('حالة التسجيل في تقرير الشهر (D243)', () => {
  it('رمز الحالة بعد الاسم، وعلامة الخروج تغلبه، والمفتاح بالمستعمل فقط', () => {
    const lapsed = { ...row('أ', null), state: 'lapsed' };
    const leave = { ...row('ب', null), state: 'paused/temporary' };
    const gone = { ...row('ج', { in: 'continuing', from: null, out: 'left', to: null }), state: 'lapsed' };
    const ok = { ...row('د', null), state: 'regular' };
    expect(nameWithMark(lapsed)).toBe('أ ○');
    expect(nameWithMark(leave)).toBe('ب ◔');
    expect(nameWithMark(gone)).toBe('ج ✕');
    expect(nameWithMark(ok)).toBe('د');
    expect(marksLegend({ rows: [lapsed, leave, gone, ok] })).toBe('✕ انقطع عنها · ◔ متوقف (إجازة) · ○ منقطع');
  });
  it('تشكّل الحلقة يذكر المتوقفين والمنقطعين من طلاب آخر الشهر', () => {
    expect(movementLine({ movement: { ...mv, paused: 2, lapsed: 1 } })).toContain('في آخر الشهر 15 · منهم متوقفون 2 · منهم منقطعون 1');
    expect(movementLine({ movement: mv })).not.toContain('منهم');
  });
});
