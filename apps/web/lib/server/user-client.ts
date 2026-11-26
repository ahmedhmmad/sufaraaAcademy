// عميل Supabase بتوكن المستخدم نفسه: كل ما يمر عبره يخضع لـ RLS وصلاحياته.
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { supabaseServerConfig } from './config';

/** دور الجلسة من تطبيق المعلم (D185 (7)): `x-sufraa-role: teacher` يحصر الصلاحيات في القاعدة بدور المعلم؛ غيره يُهمل */
export function sessionRoleHeader(request: Request): Record<string, string> {
  return request.headers.get('x-sufraa-role') === 'teacher' ? { 'x-sufraa-role': 'teacher' } : {};
}

/** [request]: يمرَّر دور الجلسة منه إلى القاعدة (تطبيق المعلم) */
export function createUserClient(token: string, request?: Request): SupabaseClient {
  const { url, anonKey } = supabaseServerConfig();
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}`, ...(request ? sessionRoleHeader(request) : {}) } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** عميل بالمفتاح العام وحده بلا جلسة محفوظة: للتحقق من كلمة مرور (الدخول لا يُخزَّن ولا يُجدَّد). */
export function createAnonClient(): SupabaseClient {
  const { url, anonKey } = supabaseServerConfig();
  return createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
}
