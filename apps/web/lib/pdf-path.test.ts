import { describe, expect, it } from 'vitest';
import { safePrintPath } from './pdf-path';
import { MAX_PARALLEL, PdfBusyError, slotStats, withSlot } from './server/pdf-render';

describe('تنزيل PDF من الخادم (D139)', () => {
  it('يقبل صفحات الطباعة وحدها ويحذف auto', () => {
    expect(safePrintPath('/table-print/metrics?from=2026-11-01&auto=1')).toBe('/table-print/metrics?from=2026-11-01');
    expect(safePrintPath('/report-print/42f04aec-ae64-4373-adcc-7d3069e3fcd2?m=2026-11')).toBe('/report-print/42f04aec-ae64-4373-adcc-7d3069e3fcd2?m=2026-11');
    expect(safePrintPath('/finance-print?from=2026-01-01&to=2026-11-20')).toBe('/finance-print?from=2026-01-01&to=2026-11-20');
  });

  it('يرفض كل مسار آخر (منع SSRF)', () => {
    for (const bad of [null, '', 'table-print/x', '//evil.com/table-print/x', 'http://evil.com/table-print/x', '/api/v1/me', '/table-print/../api/v1/me', '/table-print/%2e%2e/api', '/table-print/a/b', '/students', '/\\evil.com', '/table-print/x y']) {
      expect(safePrintPath(bad), String(bad)).toBeNull();
    }
  });

  it(`الطابور: ${MAX_PARALLEL} متزامنتان على الأكثر، وطلب واحد لكل مستخدم`, async () => {
    let peak = 0;
    let now = 0;
    const job = () =>
      new Promise<void>((r) => {
        now += 1;
        peak = Math.max(peak, now);
        setTimeout(() => {
          now -= 1;
          r();
        }, 20);
      });
    const first = withSlot('u1', job);
    await expect(withSlot('u1', job)).rejects.toBeInstanceOf(PdfBusyError);
    await Promise.all([first, withSlot('u2', job), withSlot('u3', job), withSlot('u4', job)]);
    expect(peak).toBe(MAX_PARALLEL);
    expect(slotStats()).toEqual({ running: 0, waiting: 0 });
  });
});
