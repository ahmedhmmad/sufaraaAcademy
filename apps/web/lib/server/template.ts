// قالب التصميم المعتمد (D60): classic أو figma. استدعاء واحد لكل طلب (cache) يشاركه التخطيط والصفحات.
import { cache } from 'react';
import { createSupabaseServer } from '@/lib/supabase/server';

export type UiTemplate = 'classic' | 'figma';

export const getTemplate = cache(async (): Promise<UiTemplate> => {
  const supabase = await createSupabaseServer();
  const { data } = await supabase.rpc('get_ui_template');
  return data === 'figma' ? 'figma' : 'classic';
});
