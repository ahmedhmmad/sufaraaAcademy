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

export async function requestSession(request: Request): Promise<RequestSession> {
  const match = /^Bearer\s+(\S+)$/i.exec(request.headers.get('authorization') ?? '');
  if (match?.[1]) {
    const token = match[1];
    const supabase = createUserClient(token);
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
