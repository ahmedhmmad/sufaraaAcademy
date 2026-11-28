import { cache } from 'react';
import type { SupabaseClient } from '@supabase/supabase-js';

// القائمة والرئيسية وصفحة الانتظار تشارك نتيجة الاستدعاء في الطلب نفسه.
export const getPendingActions = cache(async (supabase: SupabaseClient) =>
  supabase.rpc('my_pending_actions'),
);
