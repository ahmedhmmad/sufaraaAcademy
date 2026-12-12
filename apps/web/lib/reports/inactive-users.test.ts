import { describe, expect, it } from 'vitest';
import { buildInactiveReport, summarize, type InactiveResult } from './inactive-users';

const u = (id: string, role: string, title: string, status: 'never' | 'entered') => ({
  user_id: id, name: `م${id}`, role, title, centers: 'النور', logins: status === 'entered' ? 1 : 0, actions: 0,
  last_login: status === 'entered' ? '2026-12-10T08:00:00Z' : null, last_action: null, status,
});
const res: InactiveResult = {
  from: '2026-12-01', to: '2026-12-10',
  users: [u('1', 'teacher', 'معلم', 'never'), u('2', 'teacher', 'معلم', 'entered'), u('3', 'secretary', 'السكرتير العام', 'never')],
  totals: { teacher: 4, secretary: 1, admin: 1 },
};

describe('تقرير من لم يستخدم الموقع', () => {
  it('يلخّص بالمسمّى والمقام كل النشطين', () => {
    expect(summarize(res)).toEqual([
      { role: 'teacher', title: 'معلم', total: 4, never: 1, entered: 1 },
      { role: 'secretary', title: 'السكرتير العام', total: 1, never: 1, entered: 0 },
    ]);
  });
  it('يبني ملخصاً ثم جدولاً لكل مسمّى، بتاريخ بلا شرطة', () => {
    const r = buildInactiveReport(res, '');
    expect(r.sections).toHaveLength(3);
    expect(r.sections[0]!.rows[0]).toEqual(['معلم', 4, 1, 1, '50%']);
    expect(r.sections[0]!.total?.values).toEqual([5, 2, 1, '60%']);
    expect(r.sections[1]!.rows[1]).toEqual([2, 'م2', 'النور', 'دخل ولم يعمل', '2026/12/10', '—']);
    expect(r.meta[0]![1]).toBe('من 2026/12/01 إلى 2026/12/10');
  });
});
