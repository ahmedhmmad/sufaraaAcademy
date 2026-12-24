import { describe, expect, it } from 'vitest';
import { pickKind } from '@/components/CircleKind';
import { isBatchPrint, safePrintPath } from '@/lib/pdf-path';
import { allReportsFileBase, allReportsPath, buildIndex, filterCircles, mapLimit, type MonthExportCircle } from './all-reports';

const circle = (id: string, x: Partial<MonthExportCircle> = {}): MonthExportCircle => ({
  id, name: `حلقة ${id}`, type: 'hifz', center_id: 'A', center: 'مركز أ', teacher: null, active: true, has_data: true, ...x,
});

describe('ملف كل تقارير الشهر (D284)', () => {
  it('يصفّي بالنوع والمركز', () => {
    const list = [circle('1'), circle('2', { type: 'course' }), circle('3', { center_id: 'B' })];
    expect(filterCircles(list, {}).map((c) => c.id)).toEqual(['1', '2', '3']);
    expect(filterCircles(list, { type: 'hifz', center: 'A' }).map((c) => c.id)).toEqual(['1']);
  });

  it('المسار مسموح للخادم ومهلته أطول، وتقرير الحلقة الواحدة على مهلته', () => {
    const path = allReportsPath({ m: '2026-10', type: 'hifz', center: 'A' });
    expect(path).toBe('/report-print/all?m=2026-10&t=hifz&c=A');
    expect(safePrintPath(`${path}&auto=1`)).toBe(path);
    expect(isBatchPrint(path)).toBe(true);
    expect(isBatchPrint('/report-print/42f04aec-ae64-4373-adcc-7d3069e3fcd2?m=2026-10')).toBe(false);
  });

  it('اسم الملف بالشهر والفلاتر', () => {
    expect(allReportsFileBase({ m: '2026-10', type: 'hifz' })).toBe('تقارير حلقات التحفيظ-2026-10');
    expect(allReportsFileBase({ m: '2026-11', type: 'course', center: 'أ/ب' })).toBe('تقارير الدورات-أ-ب-2026-11');
  });

  it('لا خلط بين النوعين: المختار، وإلا التحفيظ، والدورات لمن ليس له غيرها', () => {
    expect(pickKind('course', ['hifz'])).toBe('course');
    expect(pickKind(undefined, ['hifz', 'course'])).toBe('hifz');
    expect(pickKind('all', ['course', 'course'])).toBe('course');
    expect(pickKind(undefined, [])).toBe('hifz');
  });

  it('أرقام الفهرس تبدأ بعد صفحاته وتتراكم، ومن لا بيانات له بلا رقم', () => {
    const idx = buildIndex([circle('1'), circle('2', { has_data: false }), circle('3')], new Map([['1', 3], ['3', 1]]));
    expect(idx).toHaveLength(1);
    expect(idx[0]!.map((r) => r.page)).toEqual([2, null, 5]);
  });

  it('فهرس من أكثر من صفحة يزيح أرقام التقارير', () => {
    const list = Array.from({ length: 45 }, (_, i) => circle(String(i)));
    const idx = buildIndex(list, new Map(list.map((c) => [c.id, 1])));
    expect(idx.length).toBeGreaterThan(1);
    expect(idx.flat()).toHaveLength(45);
    expect(idx[0]![0]!.page).toBe(idx.length + 1);
    expect(idx.flat().at(-1)!.page).toBe(idx.length + 45);
  });

  it('mapLimit يحفظ الترتيب والحد، ويُفشل الكل عند خطأ (لا تقرير ناقص بصمت)', async () => {
    let now = 0;
    let peak = 0;
    const out = await mapLimit([5, 1, 3, 2], 2, async (n) => {
      peak = Math.max(peak, ++now);
      await new Promise((r) => setTimeout(r, n));
      now -= 1;
      return n * 10;
    });
    expect(out).toEqual([50, 10, 30, 20]);
    expect(peak).toBe(2);
    await expect(mapLimit([1, 2], 2, async (n) => { if (n === 2) throw new Error('x'); return n; })).rejects.toThrow('x');
  });
});
