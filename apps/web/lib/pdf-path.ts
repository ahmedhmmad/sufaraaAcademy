// المسارات المسموح للخادم بفتحها لإنشاء PDF (D139): صفحات الطباعة على ورق الأكاديمية فقط، فلا يُفتح أي رابط آخر (منع SSRF).
export const PRINT_ROUTES = ['report-print', 'circles-list-print', 'course-results-print', 'finance-print', 'payroll-print', 'request-print', 'donation-print', 'table-print', 'weekly-report-print'] as const;

const SEGMENT = /^[A-Za-z0-9_-]+$/;

/** يتحقق من المسار ويرجعه نظيفاً (بلا auto) أو null. المسار نسبي مثل /table-print/metrics?from=2026-11-01 */
export function safePrintPath(raw: string | null | undefined): string | null {
  if (!raw || raw.length > 2000 || !raw.startsWith('/') || raw.startsWith('//') || raw.includes('\\')) return null;
  let url: URL;
  try {
    url = new URL(raw, 'http://print.local');
  } catch {
    return null;
  }
  if (url.origin !== 'http://print.local') return null;
  const parts = url.pathname.split('/').slice(1);
  const [root, ...rest] = parts;
  if (!root || !(PRINT_ROUTES as readonly string[]).includes(root)) return null;
  if (rest.length > 1 || rest.some((s) => !SEGMENT.test(s))) return null;
  url.searchParams.delete('auto');
  const q = url.searchParams.toString();
  return `${url.pathname}${q ? `?${q}` : ''}`;
}

/** ملف كل تقارير الشهر (D284): كبير، فمهلته أطول من بقية الصفحات */
export const isBatchPrint = (path: string) => /^\/report-print\/all(\?|$)/.test(path);
