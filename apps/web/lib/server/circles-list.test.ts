import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { MeFull } from '@/lib/me';

const states = vi.hoisted(() => ({ load: vi.fn() }));
vi.mock('./course-states', () => ({ loadCourseStates: states.load }));
import { loadCirclesList } from './circles-list';

const circle = (id: string) => ({ id, name: id, start_date: null, plan_end_date: null, delivery_mode: null, centers: { name: 'مركز' }, courses: null, programs: null, sub_code: null });
const tables: Record<string, unknown[]> = {
  circles: ['قائمة', 'فارغة', 'منتهية'].map(circle),
  circle_teachers: [],
  enrollments: [{ circle_id: 'قائمة' }, { circle_id: 'قائمة' }, { circle_id: 'منتهية' }],
};
const client = { from: (t: string) => { const q = { select: () => q, eq: () => q, is: () => q, then: (ok: (r: unknown) => unknown) => Promise.resolve({ data: tables[t], error: null }).then(ok) }; return q; } } as never;
const me = {} as MeFull;

describe('كشف القائمة (D112، D294)', () => {
  beforeEach(() => states.load.mockReset().mockResolvedValue([
    { circle_id: 'قائمة', state: 'running' }, { circle_id: 'فارغة', state: 'running' }, { circle_id: 'منتهية', state: 'finished' },
  ]));

  it('الدورات: غير المنتهية كلها، ولو بلا طلاب، ولا تظهر المنتهية وإن بقي فيها طلاب', async () => {
    const rows = await loadCirclesList(client, me, 'course');
    expect(rows.map((r) => [r.course, r.students])).toEqual([['قائمة', 2], ['فارغة', 0]]);
  });

  it('حلقات التحفيظ كما كانت: ما فيها طلاب', async () => {
    const rows = await loadCirclesList(client, me, 'hifz');
    expect(rows.map((r) => r.course)).toEqual(['قائمة', 'منتهية']);
    expect(states.load).not.toHaveBeenCalled();
  });
});
