// عميل Supabase لمكونات الخادم (يقرأ الجلسة من الكوكيز). بتوكن المستخدم: يخضع لـ RLS.
import { createServerClient } from '@supabase/ssr';
import { cookies } from 'next/headers';
import { supabaseServerConfig } from '@/lib/server/config';
import { VIEW_AS_COOKIE, VIEW_AS_HEADER } from '@/lib/view-as';
import { AUTH_COOKIE_NAME } from './cookie';

/** هل الطلب الحالي داخل معاينة «عرض ك»؟ (وجود الكوكي؛ صحته تفحصها القاعدة) */
export async function inViewAs(): Promise<boolean> {
  return !!(await cookies()).get(VIEW_AS_COOKIE)?.value;
}

/** [asSelf]: يتجاهل المعاينة، لإنهائها وحده */
export async function createSupabaseServer({ asSelf = false }: { asSelf?: boolean } = {}) {
  const store = await cookies();
  const { url, anonKey } = supabaseServerConfig();
  const viewAs = asSelf ? undefined : store.get(VIEW_AS_COOKIE)?.value;
  const client = createServerClient(url, anonKey, {
    cookieOptions: { name: AUTH_COOKIE_NAME },
    ...(viewAs ? { global: { headers: { [VIEW_AS_HEADER]: viewAs } } } : {}),
    cookies: {
      getAll: () => store.getAll(),
      setAll: (list) => {
        try {
          for (const { name, value, options } of list) store.set(name, value, options);
        } catch {
          // استُدعي من مكوّن خادم للقراءة فقط: الوسيط (middleware) يجدد الكوكيز
        }
      },
    },
  });
  if (viewAs) {
    // «عرض ك» (spec/118): المستخدم في الصفحات والمسارات هو الموظف المعروض، بمعرّف تُرجعه القاعدة بعد التحقق لا الكوكي.
    // وإن رُفضت الجلسة فلا مستخدم (requireSession ينهي المعاينة).
    const getUser = client.auth.getUser.bind(client.auth);
    client.auth.getUser = (async (jwt?: string) => {
      const res = await getUser(jwt);
      if (!res.data.user) return res;
      const { data: target } = await client.rpc('view_as_target');
      return { data: { user: typeof target === 'string' ? { ...res.data.user, id: target } : null }, error: null };
    }) as typeof client.auth.getUser;
  }
  return client;
}
