import { describe, expect, it } from 'vitest';
import { validateRows, type RawRow } from './rows';

const row = (n: number, over: Partial<RawRow> = {}): RawRow => ({ rowNumber: n, full_name: 'أحمد خالد', username: 'ahmad.k23', gender: 'ذكر', birth_date: '', email: '', ...over });
const C = '11111111-1111-4111-8111-111111111111';

describe('validateRows', () => {
  it('يحوّل الطالب الصالح إلى جسم طلب مطابق لـ Admin API', () => {
    const { valid, issues } = validateRows('student', C, [row(2, { birth_date: '2012-05-01' })]);
    expect(issues).toEqual([]);
    expect(valid[0]!.body).toEqual({ kind: 'student', full_name: 'أحمد خالد', username: 'ahmad.k23', center_id: C, gender: 'm', birth_date: '2012-05-01' });
  });

  it('المعلم يصير staff بدور teacher ويقبل البريد', () => {
    const { valid } = validateRows('teacher', C, [row(2, { email: 'T@Example.org' })]);
    expect(valid[0]!.body).toMatchObject({ kind: 'staff', membership_role: 'teacher', email: 't@example.org' });
  });

  it('يرفض الاسم القصير واسم المستخدم الخاطئ والمحجوز والجنس والتاريخ', () => {
    const { valid, issues } = validateRows('student', C, [
      row(2, { full_name: 'أ' }),
      row(3, { username: 'ab' }),
      row(4, { username: 'tel.123456' }),
      row(5, { gender: 'x' }),
      row(6, { birth_date: '01/05/2012' }),
    ]);
    expect(valid).toEqual([]);
    expect(issues.map((i) => i.rowNumber)).toEqual([2, 3, 4, 5, 6]);
  });

  it('يكشف تكرار اسم المستخدم داخل الملف ويطبّعه بحروف صغيرة', () => {
    const { valid, issues } = validateRows('student', C, [row(2), row(3, { username: 'AHMAD.K23' })]);
    expect(valid).toHaveLength(1);
    expect(issues[0]).toEqual({ rowNumber: 3, messages: ['اسم المستخدم مكرر في الصف 2'] });
  });
});
