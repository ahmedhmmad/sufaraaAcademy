import { describe, expect, it } from 'vitest';
import { lacksTeacher } from './vacant-circle';

describe('شارة «بلا معلم» (D303 م-4)', () => {
  const c = { active: true, finished: false, students: 5, teacher: null };
  it('حلقة نشطة فيها طلاب وبلا معلم رئيسي', () => expect(lacksTeacher(c)).toBe(true));
  it.each([
    ['لها معلم', { teacher: 'نور' }],
    ['بلا طلاب', { students: 0 }],
    ['موقوفة', { active: false }],
    ['دورة منتهية', { finished: true }],
  ])('لا شارة: %s', (_, x) => expect(lacksTeacher({ ...c, ...x })).toBe(false));
});
