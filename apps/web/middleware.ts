import { createServerClient } from '@supabase/ssr';
import { NextResponse, type NextRequest } from 'next/server';
import { AUTH_COOKIE_NAME } from '@/lib/supabase/cookie';
import { isLandingHost } from '@/lib/landing-host';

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
  // صفحة الهبوط (D99): النطاق الرئيسي يعرض صفحة الهبوط على «/»، وكل مسار آخر فيه يُحوَّل إلى نطاق التطبيق.
  const reqHost = request.headers.get('x-forwarded-host')?.split(',')[0]?.trim() || request.headers.get('host');
  const appUrl = process.env.PUBLIC_APP_URL;
  if (appUrl && isLandingHost(reqHost, appUrl)) {
    const p = request.nextUrl.pathname;
    // إعادة الكتابة «/» ← /landing في next.config (beforeFiles): إعادة الكتابة من الوسيط خلف الوكيل
    // تُعامَل وجهةً خارجية (https://localhost:3000) فتفشل.
    if (p === '/' || p === '/landing') return NextResponse.next({ request });
    // الوجهة ثابتة (أصل التطبيق) والمسار يُسند حقلاً فلا إعادة توجيه مفتوحة
    const dest = new URL(appUrl);
    dest.pathname = p;
    dest.search = request.nextUrl.search;
    return NextResponse.redirect(dest);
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
  const isPublic = path === '/login' || path === '/landing' || path.startsWith('/verify/') || path === '/privacy' || path === '/delete-account';

  if (!user && !isPublic) {
    return NextResponse.redirect(publicUrl(request, '/login'));
  }
  if (user && path === '/login') {
    return NextResponse.redirect(publicUrl(request, '/'));
  }
  return response;
}

export const config = {
  // auth/v1 و rest/v1: واجهات Supabase عبر وكيل next.config (تفحص توكنها بنفسها)
  matcher: ['/((?!api/|auth/v1/|rest/v1/|_next/|favicon.ico|logo).*)'],
};
