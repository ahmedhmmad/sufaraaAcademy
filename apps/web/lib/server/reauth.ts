// إعادة التحقق بكلمة المرور لعمليات حساسة على حساب المستخدم نفسه (رفع توقيعه أو حذفه، spec/44).
// الدخول بعميل لا يحفظ جلسة، ثم تُنهى جلسة التحقق فوراً فلا تبقى جلسة إضافية.
import type { User } from '@supabase/supabase-js';
import { createAnonClient } from './user-client';

export type ReauthResult = 'ok' | 'wrong' | 'rate_limited' | 'no_email';

export async function verifyOwnPassword(user: User, password: string): Promise<ReauthResult> {
  if (!user.email) return 'no_email';
  if (!password || password.length > 128) return 'wrong';
  const client = createAnonClient();
  const { data, error } = await client.auth.signInWithPassword({ email: user.email, password });
  if (error) return error.status === 429 ? 'rate_limited' : 'wrong';
  if (data.user?.id !== user.id) return 'wrong';
  await client.auth.signOut({ scope: 'local' }).catch(() => undefined);
  return 'ok';
}
