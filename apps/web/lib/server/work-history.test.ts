import { describe, expect, it } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { loadWorkHistory } from './work-history';

// منطق البرنامج والحد في الدالة circle_work_history (pgTAP 134)؛ هنا: طلب واحد بمعاملاته، وتحويل الناتج.
function fake(data: unknown, calls: unknown[][]): SupabaseClient {
  return { rpc: async (...a: unknown[]) => { calls.push(a); return { data, error: null }; }, from: () => { throw new Error('no table reads'); } } as unknown as SupabaseClient;
}

describe('سجل لوحة التسجيل بطلب واحد (spec/106)', () => {
  it('طلب واحد لكل الطلاب بحد 12 وقبل تاريخ اللوحة، والناتج بصيغة السجل', async () => {
    const calls: unknown[][] = [];
    const data = {
      a: [
        { work_date: '2026-11-29', kind: 'review', quarters: 4, note: null, start_idx: 1, end_idx: 7, program: null },
        { work_date: '2026-11-01', kind: 'new_memorization', quarters: 4, note: 'x', start_idx: 8, end_idx: 500, program: 'hifz' },
      ],
      b: [],
    };
    const h = await loadWorkHistory(fake(data, calls), 'c1', [{ student_id: 'a' }, { student_id: 'b' }], '2026-12-01');
    expect(calls).toEqual([['circle_work_history', { p_circle: 'c1', p_students: ['a', 'b'], p_limit: 12, p_before: '2026-12-01' }]]);
    expect(h.a!.find((x) => x.kind === 'new_memorization')).toEqual({ date: '2026-11-01', kind: 'new_memorization', quarters: 4, note: 'x', start: 8, end: 500, program: 'hifz' });
    expect(h.b).toBeUndefined();
  });

  it('بلا طلاب لا طلب', async () => {
    const calls: unknown[][] = [];
    expect(await loadWorkHistory(fake({}, calls), 'c1', [], '2026-12-01')).toEqual({});
    expect(calls).toEqual([]);
  });
});
