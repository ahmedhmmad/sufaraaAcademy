// الدور النشط (spec/67 ر-ج، D167): من له أكثر من دور يختار الواجهة التي يراها (قائمة، رئيسية، إجراءات).
// العرض فقط: الصلاحيات والنطاق الحقيقي يفرضهما الخادم وRLS ولا يتأثران بهذا الاختيار.
import type { MeFull } from './me';
import { TEACHER_PERMISSIONS } from './teacher-permissions';

export const ACTIVE_ROLE_COOKIE = 'active_role';

/** ترتيب الرتبة: الأعلى أولاً (للدور الافتراضي وترتيب المبدِّل) */
const RANK = ['admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant', 'center_supervisor', 'teacher', 'staff'];

/** أدوار الشخص بلا تكرار (مشرف مركز في مركزين دور واحد)، الأعلى رتبة أولاً */
export function roleKeys(me: Pick<MeFull, 'global_roles' | 'memberships'>): string[] {
  const all = [...new Set([...me.global_roles, ...me.memberships.map((m) => m.role)])];
  return all.sort((a, b) => (RANK.indexOf(a) + 100) % 100 - (RANK.indexOf(b) + 100) % 100);
}

/** الدور المحفوظ إن صحّ (من أدواره فعلاً)، وإلا الأعلى رتبة */
export function resolveActiveRole(me: Pick<MeFull, 'global_roles' | 'memberships'>, saved: string | null | undefined): string | null {
  const keys = roleKeys(me);
  if (!keys.length) return null;
  return saved && keys.includes(saved) ? saved : (keys[0] ?? null);
}

/**
 * منظور الدور: يُبقي من أدوار الشخص الدور النشط وحده، فتبني الواجهة قائمتها وصفحتها الرئيسية منه.
 * الصلاحيات الفعلية لا تُقصّ إلا في منظور المعلم (لقائمته)، والفرض الحقيقي في القاعدة دائماً.
 * من له دور واحد لا يتغير عنده شيء.
 */
export function viewAsRole<T extends Pick<MeFull, 'global_roles' | 'memberships'> & Partial<Pick<MeFull, 'effective_permissions'>>>(me: T, active: string | null): T & { active_role: string | null; available_roles: string[] } {
  const available = roleKeys(me);
  if (available.length < 2 || !active) return { ...me, active_role: active, available_roles: available };
  return {
    ...me,
    global_roles: me.global_roles.filter((r) => r === active),
    memberships: me.memberships.filter((m) => m.role === active),
    // منظور المعلم يعرض قائمة المعلم فقط (صلاحيات المشرف لا تُظهر عناصر في قائمته)
    ...(active === 'teacher' && me.effective_permissions ? { effective_permissions: me.effective_permissions.filter((p) => TEACHER_PERMISSIONS.includes(p.permission)) } : {}),
    active_role: active,
    available_roles: available,
  };
}
