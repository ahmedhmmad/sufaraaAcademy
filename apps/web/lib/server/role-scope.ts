// نطاق العرض بحسب الدور النشط (D167): من جمع أدواراً (معلم ومشرف ومدير) تُظهر له الدالة في القاعدة كل ما يحق له،
// فيُقصّ العرض هنا على نطاق الدور المختار: المعلم لحلقاته، ومشرف المركز لمراكزه، وغيرهما بلا قص.
// العرض فقط؛ الصلاحية والبيانات الفعلية في القاعدة لا تتغير.
import type { SupabaseClient } from '@supabase/supabase-js';
import { cookies } from 'next/headers';
import { ACTIVE_ROLE_COOKIE, resolveActiveRole, roleKeys } from '@/lib/active-role';
import type { MeFull } from '@/lib/me';

export interface RoleScope {
  role: 'teacher' | 'center_supervisor';
  /** المعلم: حلقاته النشطة */
  circles?: { id: string; name: string }[];
  /** المشرف: مراكزه */
  centerIds?: string[];
}

type Who = Pick<MeFull, 'global_roles' | 'memberships' | 'profile'> & { active_role?: string | null; available_roles?: string[] };

export async function roleScope(supabase: SupabaseClient, me: Who): Promise<RoleScope | null> {
  const keys = me.available_roles ?? roleKeys(me);
  if (keys.length < 2) return null;
  const active = me.active_role ?? resolveActiveRole(me, (await cookies()).get(ACTIVE_ROLE_COOKIE)?.value);
  if (active === 'center_supervisor') {
    return { role: 'center_supervisor', centerIds: [...new Set(me.memberships.filter((m) => m.role === 'center_supervisor').map((m) => m.center_id))] };
  }
  if (active === 'teacher') {
    const id = (me.profile as { id?: string } | null)?.id;
    const { data } = await supabase.from('circle_teachers').select('circle_id, circles!inner(id, name, active)').eq('user_id', id ?? '').is('valid_to', null).eq('circles.active', true);
    const rows = (data ?? []) as unknown as { circle_id: string; circles: { id: string; name: string } | { id: string; name: string }[] }[];
    const circles = rows.map((r) => (Array.isArray(r.circles) ? r.circles[0] : r.circles)).filter((c): c is { id: string; name: string } => !!c);
    return { role: 'teacher', circles: [...new Map(circles.map((c) => [c.id, c])).values()] };
  }
  return null;
}

/** يقصّ صفوف فيها circle_id وcenter_id على نطاق الدور */
export function inScope<T extends { circle_id: string; center_id: string }>(rows: T[], scope: RoleScope | null): T[] {
  if (!scope) return rows;
  if (scope.circles) {
    const ids = new Set(scope.circles.map((c) => c.id));
    return rows.filter((r) => ids.has(r.circle_id));
  }
  const centers = new Set(scope.centerIds ?? []);
  return rows.filter((r) => centers.has(r.center_id));
}
