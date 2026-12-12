import { describe, expect, it } from 'vitest';
import { buildInactiveReport, byCenter, matchesUsage, STATUS_LABEL, parseUsage, summarize, type InactiveResult, type UsageStatus } from './inactive-users';

const u = (id: string, role: string, title: string, status: UsageStatus, active = true) => ({
  user_id: id, name: `م${id}`, active, role, title, centers: 'النور', logins: status === 'never' ? 0 : 1, actions: status === 'worked' ? 3 : 0,
  last_login: status === 'never' ? null : '2026-12-10T08:00:00Z', last_action: null, status,
});
const res: InactiveResult = {
  from: '2026-12-01', to: '2026-12-10',
  users: [u('1', 'teacher', 'معلم', 'never'), u('2', 'teacher', 'معلم', 'entered'), u('4', 'teacher', 'معلم', 'worked'), u('3', 'secretary', 'السكرتير العام', 'worked', false)],
};

describe('تقرير استخدام الموقع', () => {
  it('الملخص يشمل كل الطاقم لا من لم يستخدم فقط', () => {
    expect(summarize(res)).toEqual([
      { role: 'teacher', title: 'معلم', total: 3, worked: 1, entered: 1, never: 1 },
      { role: 'secretary', title: 'السكرتير العام', total: 1, worked: 1, entered: 0, never: 0 },
    ]);
  });
  it('فلتر الاستخدام', () => {
    expect(res.users.filter((x) => matchesUsage(x, 'unused')).map((x) => x.user_id)).toEqual(['1', '2']);
    expect(res.users.filter((x) => matchesUsage(x, 'all'))).toHaveLength(4);
    expect(parseUsage('xx')).toBe('all');
  });
  it('الجداول تحترم الفلتر والملخص لا يتأثر به', () => {
    const r = buildInactiveReport(res, 'unused');
    expect(r.sections).toHaveLength(2);
    expect(r.sections[0]!.rows[0]).toEqual(['معلم', 3, 1, 1, 1, '33%']);
    expect(r.sections[0]!.total?.values).toEqual([4, 2, 1, 1, '50%']);
    expect(r.sections[1]!.rows[1]).toEqual([2, 'م2', 'النور', 'دخل ولم يعمل', '2026/12/10', '—']);
    const full = buildInactiveReport(res, 'all');
    expect(full.sections[2]!.rows[0]![1]).toBe('م3 (معطَّل)');
  });
});

describe('الترتيب والتسمية', () => {
  it('الترتيب بالمركز ثم الاسم داخل المسمّى', () => {
    const mk = (id: string, name: string, centers: string) => ({ ...u(id, 'teacher', 'معلم', 'never'), name, centers });
    const list = [mk('1', 'ب', 'مركز ج'), mk('2', 'ت', 'مركز ب'), mk('3', 'ب', 'مركز ب'), mk('4', 'ج', 'مركز أ')];
    expect(list.sort(byCenter).map((x) => x.user_id)).toEqual(['4', '3', '2', '1']);
  });
  it('من لم يدخل يُسمّى «لم يدخل في الفترة» لأن آخر دخوله قد يسبقها', () => {
    expect(STATUS_LABEL.never).toBe('لم يدخل في الفترة');
  });
});
