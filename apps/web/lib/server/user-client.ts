// عميل Supabase بتوكن المستخدم نفسه: كل ما يمر عبره يخضع لـ RLS وصلاحياته.
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { supabasePublicConfig } from './config';

export function createUserClient(token: string): SupabaseClient {
  const { url, anonKey } = supabasePublicConfig();
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
