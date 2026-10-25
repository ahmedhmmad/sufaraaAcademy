// الملف الوحيد المسموح له بمفتاح service_role (الخطة 3.4).
// اختبار lib/server/service-role-guard.test.ts يفشل إذا ظهر المفتاح في أي ملف آخر.
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { requireEnv } from './config';

export type AdminClient = SupabaseClient;

export function createAdminClient(): AdminClient {
  return createClient(requireEnv('NEXT_PUBLIC_SUPABASE_URL'), requireEnv('SUPABASE_SERVICE_ROLE_KEY'), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
