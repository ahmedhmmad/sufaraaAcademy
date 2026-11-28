// مسمّيات الأدوار المعدّلة (D116): من جدول role_titles، والافتراضية من ROLE_LABELS_AR إن لم تُقرأ.
import { cache } from 'react';
import type { SupabaseClient } from '@supabase/supabase-js';
import { ROLE_LABELS_AR } from '@/lib/gate';

export const getRoleTitles = cache(async (supabase: SupabaseClient): Promise<Record<string, string>> => {
  const { data } = await supabase.from('role_titles').select('role, title');
  const out: Record<string, string> = { ...ROLE_LABELS_AR };
  for (const r of data ?? []) out[r.role as string] = r.title as string;
  return out;
});
