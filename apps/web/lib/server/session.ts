// جلسة الخادم لصفحات التطبيق: المستخدم و me()، مع توجيه البوابات (دخول، تغيير كلمة، MFA).
import { cache } from 'react';
import { cookies } from 'next/headers';
import { ACTIVE_ROLE_COOKIE, resolveActiveRole, viewAsRole } from '@/lib/active-role';
import { redirect } from 'next/navigation';
import { gateFor } from '@/lib/gate';
import type { MeFull } from '@/lib/me';
import { createSupabaseServer } from '@/lib/supabase/server';
import { VIEW_AS_COOKIE, VIEW_AS_EXIT, VIEW_AS_ROLE_COOKIE } from '@/lib/view-as';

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
  const store = await cookies();
  // «عرض ك» (spec/118): الهوية والبيانات للموظف المعروض (createSupabaseServer)
  const viewAs = store.get(VIEW_AS_COOKIE)?.value ?? null;
  // جلسة معاينة انتهت أو لا تخص هذا الحساب
  if (viewAs && !s.user) redirect(VIEW_AS_EXIT);
  if (!s.user) redirect('/login');
  // قفل «حدّث بياناتك» (D277) لا يمنع المدير من مشاهدة الشاشات خلفه؛ يُذكر في شريط المعاينة
  const locked = !!s.me?.teacher_profile_pending;
  const gate = gateFor(viewAs && s.me ? { ...s.me, teacher_profile_pending: false } : s.me);
  if (viewAs && gate && gate !== '/mfa') redirect(VIEW_AS_EXIT);
  if (gate === '/login') redirect('/inactive');
  if (gate) redirect(gate);
  // D167: منظور الدور النشط (للعرض فقط؛ الصلاحيات في القاعدة)
  const saved = store.get(viewAs ? VIEW_AS_ROLE_COOKIE : ACTIVE_ROLE_COOKIE)?.value;
  const base = s.me as MeFull;
  const me = viewAsRole(base, resolveActiveRole(base, saved)) as MeFull & { active_role: string | null; available_roles: string[] };
  return { supabase: s.supabase, user: s.user, me, viewAs: viewAs ? { session: viewAs, locked } : null };
}
