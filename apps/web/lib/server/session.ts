// جلسة الخادم لصفحات التطبيق: المستخدم و me()، مع توجيه البوابات (دخول، تغيير كلمة، MFA).
import { cache } from 'react';
import { cookies } from 'next/headers';
import { ACTIVE_ROLE_COOKIE, resolveActiveRole, viewAsRole } from '@/lib/active-role';
import { redirect } from 'next/navigation';
import { gateFor } from '@/lib/gate';
import type { MeFull } from '@/lib/me';
import { createSupabaseServer } from '@/lib/supabase/server';

export const authenticatedClient = cache(async () => {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return { supabase, user };
});

const load = cache(async () => {
  const { supabase, user } = await authenticatedClient();
  if (!user) return { supabase, user: null, me: null as MeFull | null };
  const { data } = await supabase.rpc('me');
  const me = (data ?? null) as MeFull | null;
  // D77: من فعّل التحقق بخطوتين لحسابه يُطلب منه الرمز في كل جلسة جديدة (aal1)؛ ومن لم يفعّله لا يُطلب منه شيء
  if (me) me.mfa_pending = (user.factors ?? []).some((f) => f.status === 'verified');
  return { supabase, user, me };
});

/** الجلسة بلا توجيه: لصفحة إكمال البيانات (D277) التي هي نفسها وجهة التوجيه */
export const sessionState = load;

/** يوجّه غير المسجلين وغير المكتملين (كلمة مؤقتة، MFA، حساب غير مفعّل) ويرجع جلسة جاهزة. */
export async function requireSession() {
  const s = await load();
  if (!s.user) redirect('/login');
  const gate = gateFor(s.me);
  if (gate === '/login') redirect('/inactive');
  if (gate) redirect(gate);
  // D167: منظور الدور النشط (للعرض فقط؛ الصلاحيات في القاعدة)
  const saved = (await cookies()).get(ACTIVE_ROLE_COOKIE)?.value;
  const base = s.me as MeFull;
  const me = viewAsRole(base, resolveActiveRole(base, saved)) as MeFull & { active_role: string | null; available_roles: string[] };
  return { supabase: s.supabase, user: s.user, me };
}
