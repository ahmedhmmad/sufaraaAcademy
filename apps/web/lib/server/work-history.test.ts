import { describe, expect, it } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { loadWorkHistory } from './work-history';

type Row = { student_id: string; work_date: string; kind: string; quarters: number; note: null; start_idx: number | null; end_idx: number | null; program: string | null };

/** عميل وهمي ينفّذ مرشحات الاستعلام على صفوف ثابتة (eq/is/in/or/lt/order/limit). */
function fake(rows: Row[]): SupabaseClient {
  const q = (preds: ((r: Row) => boolean)[], lim = Infinity): any => {
    const add = (p: (r: Row) => boolean) => q([...preds, p], lim);
    return {
      select: () => q(preds, lim),
      eq: (c: keyof Row, v: unknown) => add((r) => r[c] === v),
      in: (c: keyof Row, v: unknown[]) => add((r) => v.includes(r[c])),
      is: (c: string, v: null) => add((r) => (c === 'voided_at' ? true : (r as any)[c] === v)),
      not: (c: keyof Row, _op: string, _v: null) => add((r) => r[c] != null),
      lt: (c: keyof Row, v: string) => add((r) => (r[c] as string) < v),
      or: (expr: string) => {
        const m = /program\.eq\.(\w+),program\.is\.null/.exec(expr)!;
        return add((r) => r.program === m[1] || r.program == null);
      },
      order: () => q(preds, lim),
      limit: (n: number) => q(preds, n),
      then: (res: (v: { data: Row[]; error: null }) => void) =>
        res({ data: rows.filter((r) => preds.every((p) => p(r))).sort((a, b) => b.work_date.localeCompare(a.work_date)).slice(0, lim), error: null }),
    };
  };
  return { from: () => q([]) } as unknown as SupabaseClient;
}

const day = (n: number) => `2026-11-${String(n).padStart(2, '0')}`;
const row = (sid: string, d: string, kind: string, program: string | null, end: number | null = null): Row => ({ student_id: sid, work_date: d, kind, quarters: 4, note: null, start_idx: end, end_idx: end, program });

describe('سجل الطالب لبرنامجه الحالي (spec/106)', () => {
  it('طالب عاد للتحفيظ بعد أسابيع تجويد يبقى له آخر حفظ تحفيظ', async () => {
    const rows = [row('a', day(1), 'new_memorization', null, 500)];
    for (let n = 2; n <= 29; n++) rows.push(row('a', day(n), 'new_memorization', 'tajweed_improvement', 900 + n));
    for (let n = 2; n <= 29; n++) rows.push(row('b', day(n), 'review', null, 10));
    const h = await loadWorkHistory(fake(rows), [{ student_id: 'a', program: 'hifz' }, { student_id: 'b', program: null }], '2026-12-01');
    expect(h.a?.find((x) => x.kind === 'new_memorization')?.end).toBe(500);
    expect(h.a?.every((x) => x.program == null || x.program === 'hifz')).toBe(true);
  });

  it('آخر حفظ يبقى ولو كثرت المراجعات بعده، وطالب التجويد يرى تجويده فقط', async () => {
    const rows = [row('a', day(1), 'new_memorization', 'hifz', 300), row('a', day(1), 'new_memorization', 'tajweed_improvement', 700)];
    for (let n = 2; n <= 29; n++) rows.push(row('a', day(n), 'review', 'hifz', 10));
    const hifz = await loadWorkHistory(fake(rows), [{ student_id: 'a', program: 'hifz' }], '2026-12-01');
    expect(hifz.a!.find((x) => x.kind === 'new_memorization')?.end).toBe(300);
    const taj = await loadWorkHistory(fake(rows), [{ student_id: 'a', program: 'tajweed_improvement' }], '2026-12-01');
    expect(taj.a!.map((x) => x.end)).toEqual([700]);
  });
});
