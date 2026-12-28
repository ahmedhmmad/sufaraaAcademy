// تنزيل تقرير PDF مُنشأ على الخادم (D139، spec/54).   GET /api/v1/pdf?path=/table-print/metrics?from=…
// يفتح صفحة الطباعة نفسها بجلسة المستخدم (فالصلاحية كما في الشاشة) ويرجع الملف للتنزيل.
import { cookies as nextCookies } from 'next/headers';
import { NextResponse, type NextRequest } from 'next/server';
import { REASON_AR } from '@/lib/errors';
import { safePrintPath } from '@/lib/pdf-path';
import { PdfBusyError, renderOrigin, renderPrintPdf, withSlot } from '@/lib/server/pdf-render';
import { AUTH_COOKIE_NAME } from '@/lib/supabase/cookie';
import { VIEW_AS_COOKIE, VIEW_AS_ROLE_COOKIE } from '@/lib/view-as';
import { bearerToken, requestSession, sessionCookieFromToken } from '@/lib/server/request-session';

export const runtime = 'nodejs';
export const maxDuration = 300; // ملف كل التقارير (D284) أطول من بقية الصفحات

const fail = (status: number, code: string, reason?: string) =>
  NextResponse.json({ code, message_ar: reason ? REASON_AR[reason] : undefined, details: reason ? { reason } : {} }, { status });

export async function GET(request: NextRequest) {
  const path = safePrintPath(request.nextUrl.searchParams.get('path'));
  if (!path) return fail(400, 'validation_failed', 'pdf_bad_path');
  // كوكي الويب، أو توكن تطبيق المعلم (D158 م-د)
  const { user } = await requestSession(request);
  if (!user) return fail(401, 'unauthenticated');
  const token = bearerToken(request);

  // getUser يجدد الجلسة هنا إن انتهى توكنها ويكتب الكوكيز الجديدة في الرد للمستخدم، فنمرر الكوكيز الحالية بعد التجديد:
  // المتصفح الخفي يصل بتوكن صالح فلا يجدد هو الجلسة (التجديد مرتين يُبطل توكن التجديد الذي في متصفح المستخدم).
  // كوكي جلسة Supabase وحده (وأجزاؤه .0 .1…) ينتقل إلى المتصفح الخفي
  // ومن التطبيق: كوكي جلسة بتوكنه المتحقَّق منه، فتفتح الصفحة بصلاحيته نفسها
  const cookies = token
    ? [sessionCookieFromToken(token, user, AUTH_COOKIE_NAME)]
    : (await nextCookies()).getAll().filter((c) => c.name === AUTH_COOKIE_NAME || c.name.startsWith(`${AUTH_COOKIE_NAME}.`)
      // «عرض ك»: الملف كما يراه الموظف المعروض
      || c.name === VIEW_AS_COOKIE || c.name === VIEW_AS_ROLE_COOKIE);
  try {
    const t0 = Date.now();
    const { pdf, name } = await withSlot(user.id, () => renderPrintPdf(renderOrigin(request.url), path, cookies));
    // مدة الإنشاء في سجل الخادم (D185: ملاحظة بطء المعاينة) بلا بيانات شخصية: نوع الصفحة والمدة فقط
    const ms = Date.now() - t0;
    console.info(`pdf ${path.split('/')[1] ?? ''} ${ms}ms`);
    return new NextResponse(Buffer.from(pdf), {
      headers: {
        'server-timing': `render;dur=${ms}`,
        'content-type': 'application/pdf',
        'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(`${name}.pdf`)}`,
        'cache-control': 'private, no-store',
      },
    });
  } catch (e) {
    if (e instanceof PdfBusyError) return fail(429, 'rate_limited', 'pdf_busy');
    const { status, reason } = e as { status?: number; reason?: string };
    if (status === 403 || status === 404) return fail(status, status === 404 ? 'not_found' : 'forbidden', reason);
    console.error('pdf render failed', path, e);
    return fail(500, 'internal', 'pdf_render_failed');
  }
}
