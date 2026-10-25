// عميل Supabase لمكونات الخادم (يقرأ الجلسة من الكوكيز). بتوكن المستخدم: يخضع لـ RLS.
import { createServerClient } from '@supabase/ssr';
import { cookies } from 'next/headers';
import { supabasePublicConfig } from '@/lib/server/config';

export async function createSupabaseServer() {
  const store = await cookies();
  const { url, anonKey } = supabasePublicConfig();
  return createServerClient(url, anonKey, {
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
}
