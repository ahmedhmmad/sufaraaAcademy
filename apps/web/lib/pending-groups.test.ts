import { describe, expect, it } from 'vitest';
import { counted, groupPending, pendingSections, type PendingItem } from './pending-groups';

const cert = (n: number, center: string, source: string): PendingItem => ({
  kind: 'certificate', type: 'certificate', title: `شهادة · طالب ${n}`, detail: '', link: '/certificates', since: `2026-12-${10 + n}T00:00:00Z`,
  center_id: `id-${center}`, center, source_id: `s-${source}`, source,
});
const report = (n: number, center: string, period: string, circle_type: string): PendingItem => ({
  kind: 'monthly_report', type: 'monthly_report', title: `التقرير الشهري: حلقة ${n}`, detail: '', link: `/reports/monthly/${n}`, since: `2026-12-0${n}T00:00:00Z`,
  center_id: `id-${center}`, center, period, circle_type,
});
const other = (kind: string, type = kind): PendingItem => ({ kind, type, title: kind, detail: 'د', link: `/${kind}`, since: '2026-12-31T00:00:00Z' });

describe('groupPending', () => {
  it('شهادات المركز الواحد قرار واحد يفتح المركز', () => {
    const t = groupPending([cert(2, 'أم الدرداء', 'أ'), cert(1, 'أم الدرداء', 'ب'), cert(3, 'فاطمة', 'ج')]);
    expect(t).toHaveLength(2);
    expect(t[0]).toMatchObject({ name: 'أم الدرداء', detail: 'شهادتان · من دورتين أو اختبارين', since: '2026-12-11T00:00:00Z' });
    expect(new URL(t[0]!.link, 'http://x').searchParams.get('center')).toBe('id-أم الدرداء');
    expect(t[1]!.detail).toBe('شهادة واحدة · ج');
  });
  it('تقارير المركز في الشهر سطر واحد، ولا يُخلط شهران ولا التحفيظ بالدورات', () => {
    const t = groupPending([report(1, 'أ', '2026-12', 'hifz'), report(2, 'أ', '2026-12', 'hifz'), report(3, 'أ', '2026-12', 'course'), report(4, 'أ', '2026-11', 'hifz')]);
    expect(t).toHaveLength(3);
    const q = new URL(t[0]!.link, 'http://x').searchParams;
    expect(Object.fromEntries(q)).toEqual({ m: '2026-12', t: 'hifz', c: 'أ', status: 'submitted' });
    expect(t[1]!.link).toBe('/reports/monthly/3');
  });
  it('ما سواهما بند لكل سجل، والشهادة بلا حقول التجميع لا تضيع', () => {
    const old = { ...cert(1, 'أ', 'أ'), center_id: undefined };
    expect(groupPending([other('transfer'), other('transfer'), old, old])).toHaveLength(4);
  });
  it('الأقدم أولاً', () => {
    expect(groupPending([other('exam'), cert(1, 'أ', 'أ')]).map((t) => t.kind)).toEqual(['certificate', 'exam']);
  });
  it('الزر باسم الإجراء', () => {
    expect(groupPending([other('activity', 'done_teacher')])[0]!.action).toBe('تأكيد التنفيذ');
    expect(groupPending([other('exam', 'pending_approval')])[0]!.action).toBe('مراجعة الإنشاء');
  });
  it('مجموع الأقسام هو العدد المعروض، ولو كان النوع جديداً', () => {
    const t = groupPending([other('student_data'), other('new_kind'), cert(1, 'أ', 'أ'), cert(2, 'أ', 'أ')]);
    expect(pendingSections(t).reduce((n, s) => n + s.list.length, 0)).toBe(t.length);
    expect(pendingSections(t).map((s) => s.kind)).toEqual(['certificate', 'student_data', 'other']);
  });
});

it('صيغ العدد', () => {
  const n = (x: number) => counted(x, ['شهادة واحدة', 'شهادتان', 'شهادات', 'شهادة']);
  expect([1, 2, 3, 10, 11, 51, 100, 103].map(n)).toEqual(['شهادة واحدة', 'شهادتان', '3 شهادات', '10 شهادات', '11 شهادة', '51 شهادة', '100 شهادة', '103 شهادات']);
});
