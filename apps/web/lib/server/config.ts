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
