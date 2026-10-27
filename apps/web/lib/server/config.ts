// قراءة الإعدادات من البيئة. الأسرار لا تُقرأ إلا هنا وفي admin-client.ts.

export function requireEnv(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`متغير البيئة ${name} مفقود`);
  return value;
}

/** نطاق الأكاديمية: يُشتق منه البريد الاصطناعي لأسماء المستخدمين. */
export function academyDomain(): string {
  return process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
}

export function supabasePublicConfig() {
  return {
    url: requireEnv('NEXT_PUBLIC_SUPABASE_URL'),
    anonKey: requireEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY'),
  };
}

/**
 * عنوان Supabase لكود الخادم: على الـ VPS يمر عبر البوابة المحلية (SUPABASE_INTERNAL_URL) بدل الدوران عبر العنوان العام.
 * المتصفح والتطبيقات الخارجية يستخدمون NEXT_PUBLIC_SUPABASE_URL.
 */
export function supabaseServerUrl(): string {
  return process.env.SUPABASE_INTERNAL_URL || requireEnv('NEXT_PUBLIC_SUPABASE_URL');
}

export function supabaseServerConfig() {
  return { url: supabaseServerUrl(), anonKey: requireEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY') };
}
