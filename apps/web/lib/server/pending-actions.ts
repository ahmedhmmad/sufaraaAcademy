import { cache } from 'react';
import type { SupabaseClient } from '@supabase/supabase-js';
import { groupPending, type PendingItem } from '@/lib/pending-groups';

// القائمة والرئيسية وصفحة الانتظار تشارك نتيجة الاستدعاء في الطلب نفسه، والعدد فيها كلها عدد القرارات (D306).
export const getPendingTasks = cache(async (supabase: SupabaseClient) => {
  const { data, error } = await supabase.rpc('my_pending_actions');
  return { tasks: groupPending((data ?? []) as PendingItem[]), error };
});
