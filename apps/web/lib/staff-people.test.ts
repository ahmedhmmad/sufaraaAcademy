import { describe, expect, it } from 'vitest';
import { distinctPeople, groupByPerson, joinCenters } from './staff-people';

const m = (user_id: string, role: string, center: string | null) => ({ user_id, role, c: center ? { id: `c-${center}`, name: center } : null });

describe('صف واحد للشخص (D272)', () => {
  const rows = [
    m('u1', 'center_supervisor', 'أم الدرداء'),
    m('u2', 'teacher', 'النور'),
    m('u1', 'center_supervisor', 'فاطمة الزهراء'),
    m('u1', 'center_supervisor', 'أبو الدرداء'),
    m('u1', 'teacher', 'النور'),
  ];
  const people = groupByPerson(rows, (r) => r.c);

  it('الشخص بعدة مراكز صف واحد، ومراكزه مرتبة بلا تكرار', () => {
    expect(people).toHaveLength(2);
    const u1 = people.find((p) => p.user_id === 'u1')!;
    expect(u1.centers.map((c) => c.name)).toEqual(['أبو الدرداء', 'النور', 'أم الدرداء', 'فاطمة الزهراء']);
    expect(u1.items).toHaveLength(4);
  });
  it('أدواره كلها بترتيب الأولوية لا يضيع منها شيء', () => {
    expect(people.find((p) => p.user_id === 'u1')!.roles).toEqual(['center_supervisor', 'teacher']);
  });
  it('ترتيب الأشخاص بأول ظهور', () => {
    expect(people.map((p) => p.user_id)).toEqual(['u1', 'u2']);
  });
  it('العدّ بالأشخاص لا بالعضويات', () => {
    expect(distinctPeople(rows)).toBe(2);
    expect(distinctPeople(rows.filter((r) => r.role === 'center_supervisor'))).toBe(1);
  });
  it('دور عام بلا مركز', () => {
    const p = groupByPerson([m('g', 'secretary', null)], (r) => r.c);
    expect(p[0]!.centers).toEqual([]);
  });
  it('دمج أسماء المراكز بفاصلة', () => {
    expect(joinCenters(['ب', 'أ', 'ب', ''])).toBe('أ، ب');
    expect(joinCenters([])).toBe('');
  });
});
