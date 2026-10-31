// جلسة الخادم لصفحات التطبيق: المستخدم و me()، مع توجيه البوابات (دخول، تغيير كلمة، MFA).
import { cache } from 'react';
import { redirect } from 'next/navigation';
import { gateFor } from '@/lib/gate';
import type { MeFull } from '@/lib/me';
import { createSupabaseServer } from '@/lib/supabase/server';

const load = cache(async () => {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { supabase, user: null, me: null as MeFull | null };
  const { data } = await supabase.rpc('me');
  const me = (data ?? null) as MeFull | null;
  // D77: من فعّل التحقق بخطوتين لحسابه يُطلب منه الرمز في كل جلسة جديدة (aal1)؛ ومن لم يفعّله لا يُطلب منه شيء
  if (me) me.mfa_pending = (user.factors ?? []).some((f) => f.status === 'verified');
  return { supabase, user, me };
});

/** يوجّه غير المسجلين وغير المكتملين (كلمة مؤقتة، MFA، حساب غير مفعّل) ويرجع جلسة جاهزة. */
export async function requireSession() {
  const s = await load();
  if (!s.user) redirect('/login');
  const gate = gateFor(s.me);
  if (gate === '/login') redirect('/inactive');
  if (gate) redirect(gate);
  return { supabase: s.supabase, user: s.user, me: s.me as MeFull };
}
