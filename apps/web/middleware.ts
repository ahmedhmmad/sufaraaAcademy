import { createServerClient } from '@supabase/ssr';
import { NextResponse, type NextRequest } from 'next/server';
import { AUTH_COOKIE_NAME } from '@/lib/supabase/cookie';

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
  const isPublic = path === '/login' || path.startsWith('/verify/');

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
  matcher: ['/((?!api/|auth/v1/|rest/v1/|_next/|favicon.ico|logo.jpg).*)'],
};
