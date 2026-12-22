'use client';

import { createBrowserClient } from '@supabase/ssr';
import { authBlockedInViewAs, VIEW_AS_HEADER, VIEW_AS_READ_ONLY } from '@/lib/view-as';
import { AUTH_COOKIE_NAME } from './cookie';

/** جلسة المعاينة التي رُسمت بها الصفحة (لا الكوكي): صفحة معاينة قديمة لا تتحول إلى كتابة بحساب المدير بعد إنهائها */
export const pageViewAs = () => document.querySelector<HTMLElement>('[data-view-as]')?.dataset.viewAs || null;

const viewAsFetch: typeof fetch = (input, init) => {
  const session = typeof document === 'undefined' ? null : pageViewAs();
  if (!session) return fetch(input, init);
  const url = input instanceof Request ? input.url : String(input);
  const method = init?.method ?? (input instanceof Request ? input.method : 'GET');
  if (authBlockedInViewAs(method, url)) {
    return Promise.resolve(new Response(JSON.stringify({ code: 'view_as_read_only', message: VIEW_AS_READ_ONLY }), { status: 403, headers: { 'content-type': 'application/json' } }));
  }
  if (!url.includes('/rest/v1/')) return fetch(input, init);
  const headers = new Headers(init?.headers ?? (input instanceof Request ? input.headers : undefined));
  headers.set(VIEW_AS_HEADER, session);
  return fetch(input, { ...init, headers });
};

// المتغيرات تُقرأ ثابتة هنا ليستبدلها Next.js وقت البناء
export function createSupabaseBrowser() {
  return createBrowserClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
    cookieOptions: { name: AUTH_COOKIE_NAME },
    global: { fetch: viewAsFetch },
  });
}

export const ACADEMY_DOMAIN = process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
