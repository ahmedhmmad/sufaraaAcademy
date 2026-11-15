/**
 * صفحة الهبوط (D99): النطاق الرئيسي يُشتق من عنوان التطبيق بحذف البادئة «app.»،
 * فلا إعداد إضافي: PUBLIC_APP_URL=https://app.example.com يجعل example.com و www.example.com نطاقَي الهبوط.
 * وإن لم يبدأ عنوان التطبيق بـ«app.» فلا نطاق هبوط (التطبيق يشغل النطاق كله).
 */
export function landingHosts(appUrl: string | undefined): string[] {
  if (!appUrl) return [];
  let host: string;
  try {
    host = new URL(appUrl).hostname.toLowerCase();
  } catch {
    return [];
  }
  if (!host.startsWith('app.')) return [];
  const root = host.slice(4);
  return [root, `www.${root}`];
}

export function isLandingHost(host: string | null | undefined, appUrl: string | undefined): boolean {
  if (!host) return false;
  const name = host.toLowerCase().split(':')[0] ?? '';
  return landingHosts(appUrl).includes(name);
}
