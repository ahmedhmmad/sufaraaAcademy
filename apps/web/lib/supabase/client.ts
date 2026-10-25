'use client';

import { createBrowserClient } from '@supabase/ssr';

// المتغيرات تُقرأ ثابتة هنا ليستبدلها Next.js وقت البناء
export function createSupabaseBrowser() {
  return createBrowserClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!);
}

export const ACADEMY_DOMAIN = process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
