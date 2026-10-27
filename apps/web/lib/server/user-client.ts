// عميل Supabase بتوكن المستخدم نفسه: كل ما يمر عبره يخضع لـ RLS وصلاحياته.
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { supabaseServerConfig } from './config';

export function createUserClient(token: string): SupabaseClient {
  const { url, anonKey } = supabaseServerConfig();
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
