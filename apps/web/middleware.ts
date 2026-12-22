import { createServerClient } from '@supabase/ssr';
import { NextResponse, type NextRequest } from 'next/server';
import { AUTH_COOKIE_NAME } from '@/lib/supabase/cookie';
import { isLandingHost, landingHosts } from '@/lib/landing-host';
import { loginDestination } from '@/lib/login-destination';
import { blockedInViewAs, VIEW_AS_COOKIE, VIEW_AS_READ_ONLY, VIEW_AS_ROLE_COOKIE } from '@/lib/view-as';

function isPublicCatalog(path: string) {
  return /^\/elrean\/catalog(?:\/C[0-9]{2,3})?$/.test(path);
}

/**
 * عنوان إعادة التوجيه من أصل الطلب الحقيقي (خلف وكيل nginx يرى Next المضيف الداخلي localhost:3000).
 * الترويستان يضبطهما الوكيل نفسه (يستبدلهما)، والمسار ثابت من الكود فلا إعادة توجيه مفتوحة.
 */
function publicUrl(request: NextRequest, pathname: string): URL {
  const proto = request.headers.get('x-forwarded-proto')?.split(',')[0]?.trim() || request.nextUrl.protocol.replace(':', '');
  const host = request.headers.get('x-forwarded-host')?.split(',')[0]?.trim() || request.headers.get('host') || request.nextUrl.host;
  return new URL(pathname, `${proto}://${host}`);
}

// يجدد جلسة Supabase في الكوكيز، ويحوّل غير المسجلين إلى /login.
// مسارات /api تفحص التوكن بنفسها، فلا يشملها الوسيط.
export async function middleware(request: NextRequest) {
  // «عرض ك» (spec/118): لا كتابة أثناء المعاينة (نماذج الصفحات ومسارات /api؛ وRPC تمنعها القاعدة)
  if (request.cookies.has(VIEW_AS_COOKIE) && blockedInViewAs(request.method, request.nextUrl.pathname)) {
    return NextResponse.json({ code: 'forbidden', message_ar: VIEW_AS_READ_ONLY, details: { reason: 'view_as_read_only' } }, { status: 403 });
  }
  // لا يصل الوسيط إلى /api إلا أثناء المعاينة (matcher)، ولا عمل له فيه غير ما سبق
  if (request.nextUrl.pathname.startsWith('/api/')) return NextResponse.next();
  // النطاق العام يعرض صفحة الهبوط والكتالوج. مسارات الحساب والإدارة على نطاق التطبيق.
  const reqHost = request.headers.get('x-forwarded-host')?.split(',')[0]?.trim() || request.headers.get('host');
  const appUrl = process.env.PUBLIC_APP_URL;
  if (appUrl && isLandingHost(reqHost, appUrl)) {
    const p = request.nextUrl.pathname;
    // إعادة الكتابة «/» ← /landing في next.config (beforeFiles): إعادة الكتابة من الوسيط خلف الوكيل
    // تُعامَل وجهةً خارجية (https://localhost:3000) فتفشل.
    if (p === '/' || p === '/landing' || isPublicCatalog(p)) return NextResponse.next({ request });
    // الوجهة ثابتة (أصل التطبيق) والمسار يُسند حقلاً فلا إعادة توجيه مفتوحة
    const dest = new URL(appUrl);
    dest.pathname = p;
    dest.search = request.nextUrl.search;
    return NextResponse.redirect(dest);
  }
  const [landingHost] = landingHosts(appUrl);
  if (appUrl && landingHost && isPublicCatalog(request.nextUrl.pathname)) {
    const destination = new URL(appUrl);
    if (reqHost?.toLowerCase() === destination.host) {
      destination.hostname = landingHost;
      destination.pathname = request.nextUrl.pathname;
      destination.search = request.nextUrl.search;
      return NextResponse.redirect(destination);
    }
  }

  // العنوان الأصلي لصفحات الحلقة والدورة (D109): next.config يعيد كتابة /courses إلى /circles فلا تعرف الصفحة الأصل
  request.headers.set('x-req-path', request.nextUrl.pathname);
  request.headers.set('x-req-search', request.nextUrl.search);
  let response = NextResponse.next({ request });

  const supabase = createServerClient(process.env.SUPABASE_INTERNAL_URL || process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
    cookieOptions: { name: AUTH_COOKIE_NAME },
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll: (list) => {
        for (const { name, value } of list) request.cookies.set(name, value);
        response = NextResponse.next({ request });
        for (const { name, value, options } of list) response.cookies.set(name, value, options);
      },
    },
  });

  const {
    data: { user },
  } = await supabase.auth.getUser();

  const path = request.nextUrl.pathname;
  // سياسة الخصوصية وحذف الحساب عامة (D177): يقرؤها المتجر وأولياء الأمور بلا دخول
  const isPublic = isPublicCatalog(path) || path === '/login' || path === '/landing' || path.startsWith('/verify/') || path === '/privacy' || path === '/delete-account';

  if (!user && !isPublic) {
    const login = publicUrl(request, '/login');
    if (path === '/elrean/my-courses') login.searchParams.set('continue', 'my-courses');
    if (path === '/elrean/schedule') login.searchParams.set('continue', 'schedule');
    if (path === '/elrean/applications') login.searchParams.set('continue', 'applications');
    const application = /^\/elrean\/apply\/(C[0-9]{2,3})$/.exec(path);
    if (application) login.searchParams.set('continue', `apply-${application[1]}`);
    if (path === '/elrean' || path === '/elrean/settings') login.searchParams.set('continue', path === '/elrean' ? 'elrean' : 'elrean-settings');
    const toLogin = NextResponse.redirect(login);
    // انتهت جلسة المدير: لا تبقى المعاينة لمن يدخل بعده من المتصفح نفسه
    toLogin.cookies.delete(VIEW_AS_COOKIE);
    toLogin.cookies.delete(VIEW_AS_ROLE_COOKIE);
    return toLogin;
  }
  if (user && path === '/login') {
    const next = request.nextUrl.searchParams.get('continue');
    const target = loginDestination(next);
    return NextResponse.redirect(publicUrl(request, target));
  }
  return response;
}

export const config = {
  // auth/v1 و rest/v1: واجهات Supabase عبر وكيل next.config (تفحص توكنها بنفسها)
  matcher: [
    '/((?!api/|auth/v1/|rest/v1/|_next/|favicon.ico|logo|fonts/).*)',
    // «عرض ك»: مسارات /api أثناء المعاينة وحدها (الاسم ثابت هنا: Next يقرأ matcher وقت البناء)
    { source: '/api/:path*', has: [{ type: 'cookie', key: 'view_as' }] },
  ],
};
