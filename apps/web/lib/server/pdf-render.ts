// إنشاء PDF للتقارير على الخادم (D139، spec/54): Chromium خفي (playwright-core، المثبَّت للشهادات D91) يفتح صفحة الطباعة
// نفسها بجلسة المستخدم نفسه — فالصلاحية من RLS كما في الشاشة ولا service_role — وينتظر علامة الجاهزية ثم يحفظها A4.
// متصفح واحد مشترك يُعاد تشغيله إن انقطع، وصفحتان متزامنتان على الأكثر والباقي في طابور، وطلب واحد لكل مستخدم.
import type { Browser } from 'playwright-core';
import { isBatchPrint } from '@/lib/pdf-path';

export const MAX_PARALLEL = 2;
const MAX_QUEUE = 20;
const READY_TIMEOUT = 15_000;
const TOTAL_TIMEOUT = 30_000;
/** ملف كل تقارير الشهر (D284): عشرات التقارير في صفحة طباعة واحدة */
const BATCH_TIMEOUT = 180_000;

let browser: Promise<Browser> | null = null;
function getBrowser(): Promise<Browser> {
  if (!browser) {
    browser = import('playwright-core')
      .then(({ chromium }) => chromium.launch({ executablePath: process.env.CHROMIUM_PATH || undefined, args: ['--no-sandbox', '--font-render-hinting=none'] }))
      .then((b) => {
        b.on('disconnected', () => (browser = null));
        return b;
      })
      .catch((e) => {
        browser = null;
        throw e;
      });
  }
  return browser;
}

// ---- طابور بسيط بسعة ثابتة ----
let running = 0;
const waiting: (() => void)[] = [];
const busyUsers = new Set<string>();

export class PdfBusyError extends Error {}

/** يشغّل fn حين يتسع المكان؛ يرفض فوراً إن امتلأ الطابور أو كان للمستخدم طلب قيد التنفيذ */
export async function withSlot<T>(user: string, fn: () => Promise<T>): Promise<T> {
  if (busyUsers.has(user) || waiting.length >= MAX_QUEUE) throw new PdfBusyError();
  busyUsers.add(user);
  try {
    if (running >= MAX_PARALLEL) await new Promise<void>((r) => waiting.push(r));
    running += 1;
    try {
      return await fn();
    } finally {
      running -= 1;
      waiting.shift()?.();
    }
  } finally {
    busyUsers.delete(user);
  }
}

export const slotStats = () => ({ running, waiting: waiting.length });

/** أصل التطبيق الذي يفتحه المتصفح الخفي: الخادم نفسه داخلياً */
export function renderOrigin(requestUrl: string): string {
  if (process.env.PDF_RENDER_ORIGIN) return process.env.PDF_RENDER_ORIGIN;
  if (process.env.NODE_ENV !== 'production') return new URL(requestUrl).origin;
  return `http://127.0.0.1:${process.env.PORT || '3000'}`;
}

/** لماذا لم تُفتح صفحة الطباعة: null إن فُتحت. من لم يحدّث بياناته يُحوَّل إلى /complete-profile (D277)، فيُقال له ذلك لا «لا صلاحية» */
export function printBlock(status: number, landedPath: string, wantedPath: string): { status: 403 | 404; reason?: string } | null {
  if (status === 404) return { status: 404 };
  if (landedPath === '/complete-profile') return { status: 403, reason: 'teacher_profile_pending' };
  if (status >= 400 || !landedPath.startsWith(wantedPath)) return { status: 403 };
  return null;
}

/** يرسم مسار طباعة (مُتحقَّق منه بـ safePrintPath) إلى PDF بكوكيز جلسة المستخدم */
export async function renderPrintPdf(origin: string, path: string, cookies: { name: string; value: string }[]): Promise<{ pdf: Uint8Array; name: string }> {
  const batch = isBatchPrint(path);
  const timeout = batch ? BATCH_TIMEOUT : TOTAL_TIMEOUT;
  const b = await getBrowser();
  const ctx = await b.newContext({ locale: 'ar', viewport: { width: 1000, height: 1400 }, deviceScaleFactor: 1 });
  try {
    await ctx.addCookies(cookies.map((c) => ({ name: c.name, value: c.value, url: origin, httpOnly: true, sameSite: 'Lax' as const })));
    const page = await ctx.newPage();
    page.setDefaultTimeout(timeout);
    const res = await page.goto(origin + path, { waitUntil: 'load', timeout });
    const status = res?.status() ?? 500;
    // خطأ في الصفحة نفسها ليس منعاً: يصل المستخدم «تعذّر إنشاء الملف»
    if (status >= 500) throw new Error(`print page status ${status}`);
    // لا يحق له الصفحة أو انتهت جلسته (حُوِّل إلى الدخول)
    const block = printBlock(status, new URL(page.url()).pathname, path.split('?')[0]!);
    if (block) throw Object.assign(new Error('forbidden'), block);
    await page.waitForSelector('html[data-pdf-ready="1"]', { state: 'attached', timeout: batch ? BATCH_TIMEOUT : READY_TIMEOUT });
    const name = (await page.evaluate(() => document.documentElement.dataset.pdfName || document.title)) || 'تقرير';
    const pdf = await page.pdf({ printBackground: true, preferCSSPageSize: true });
    return { pdf, name };
  } finally {
    await ctx.close();
  }
}
