// جلسة الطلب لمسارات يستعملها الويب والتطبيق معاً (D158 م-ج): توكن Authorization إن أُرسل (تطبيق المعلم)، وإلا كوكي الويب.
// كلاهما عميل بصلاحية المستخدم نفسه (RLS)؛ ولا CSRF على مسار التوكن لأنه لا يعتمد على الكوكي.
// mfaOk: لمن فعّل التحقق بخطوتين، الجلسة دخلت بالرمز (aal2). في مسار التوكن لا جلسة محفوظة يقرؤها
// getAuthenticatorAssuranceLevel، فيُحسب من مستوى التوكن نفسه وعوامل المستخدم المؤكَّدة، ولا يُفترض النجاح.
import type { SupabaseClient, User } from '@supabase/supabase-js';
import { createSupabaseServer } from '@/lib/supabase/server';
import { createUserClient } from './user-client';

export interface RequestSession {
  supabase: SupabaseClient;
  user: User | null;
  mfaOk: boolean;
}

/** مستوى التوثيق في التوكن (aal1 أو aal2)؛ null إن تعذّرت قراءته */
export function tokenAal(token: string): string | null {
  try {
    const part = token.split('.')[1];
    if (!part) return null;
    const json = JSON.parse(Buffer.from(part.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8')) as { aal?: unknown };
    return typeof json.aal === 'string' ? json.aal : null;
  } catch {
    return null;
  }
}

/** توكن Authorization إن أُرسل، وإلا null */
export function bearerToken(request: Request): string | null {
  return /^Bearer\s+(\S+)$/i.exec(request.headers.get('authorization') ?? '')?.[1] ?? null;
}

/**
 * كوكي جلسة Supabase بتوكن التطبيق، بصيغة @supabase/ssr نفسها («base64-» + JSON مرمَّز)، لمتصفح PDF الخفي (D158 م-د):
 * يفتح صفحة الطباعة بصلاحية المستخدم كما يفعل بكوكي الويب. بلا توكن تجديد، فيلزم التطبيقَ توكنٌ صالح لدقائق (يجدده قبل الطلب).
 * لا يُستدعى إلا بعد التحقق من التوكن (getUser).
 */
export function sessionCookieFromToken(token: string, user: User, cookieName: string): { name: string; value: string } {
  let exp: number | null = null;
  try {
    const part = token.split('.')[1] ?? '';
    const claims = JSON.parse(Buffer.from(part.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8')) as { exp?: unknown };
    exp = typeof claims.exp === 'number' ? claims.exp : null;
  } catch {
    exp = null;
  }
  const now = Math.floor(Date.now() / 1000);
  const session = {
    access_token: token,
    token_type: 'bearer',
    expires_at: exp ?? now,
    expires_in: Math.max(0, (exp ?? now) - now),
    refresh_token: '',
    user: { id: user.id },
  };
  return { name: cookieName, value: `base64-${Buffer.from(JSON.stringify(session), 'utf8').toString('base64url')}` };
}

export async function requestSession(request: Request): Promise<RequestSession> {
  const match = /^Bearer\s+(\S+)$/i.exec(request.headers.get('authorization') ?? '');
  if (match?.[1]) {
    const token = match[1];
    const supabase = createUserClient(token, request); // تطبيق المعلم: دور الجلسة teacher (D185 (7))
    const { data, error } = await supabase.auth.getUser(token);
    const user = error ? null : data.user;
    const verified = (user?.factors ?? []).some((f) => f.status === 'verified');
    return { supabase, user, mfaOk: !verified || tokenAal(token) === 'aal2' };
  }
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  return { supabase, user, mfaOk: !aal || aal.nextLevel !== 'aal2' || aal.currentLevel === 'aal2' };
}
