// شكل me() وفحص الصلاحيات **للعرض فقط** (إخفاء الأزرار). الفرض الحقيقي في قاعدة البيانات دائماً.
import type { MeSummary } from './gate';

export interface EffectivePermission {
  permission: string;
  center_id: string | null;
}

export interface MeFull extends MeSummary {
  profile: NonNullable<MeSummary['profile']> & {
    id: string;
    username: string | null;
    phone: string | null;
    email: string | null;
    gender: string | null;
  };
  effective_permissions: EffectivePermission[];
  role_hidden_screens?: Record<string, string[]>;
  user_screens?: Record<string, boolean>;
}

/** هل يملك المستخدم الصلاحية (في المركز المحدد إن ذُكر، وإلا في أي مركز)؟ */
export function can(me: Pick<MeFull, 'effective_permissions'>, permission: string, centerId?: string | null): boolean {
  return me.effective_permissions.some(
    (p) =>
      p.permission === permission &&
      (p.center_id === null || centerId === undefined || centerId === null || p.center_id === centerId),
  );
}

/** المراكز التي يملك فيها صلاحية (null = كل المراكز) */
export function centersWith(me: Pick<MeFull, 'effective_permissions'>, permission: string): 'all' | string[] {
  const hits = me.effective_permissions.filter((p) => p.permission === permission);
  if (hits.some((h) => h.center_id === null)) return 'all';
  return [...new Set(hits.map((h) => h.center_id as string))];
}

const MANAGER_ROLES = ['admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor'];

/** من يطّلع على سجلات الحضور الإدارية (لا المعلم ولا الطالب ولا ولي الأمر). العرض فقط؛ الفرض في RLS. */
export function isAttendanceManager(me: Pick<MeFull, 'global_roles' | 'memberships'>): boolean {
  return me.global_roles.some((r) => MANAGER_ROLES.includes(r)) || me.memberships.some((m) => m.role === 'center_supervisor');
}

/**
 * D159/D160: قواعد الشاشات من القاعدة (me().role_hidden_screens و user_screens، تُدار من «الصلاحيات»).
 * العرض والتنقل فقط؛ الصلاحيات في القاعدة تفرض ما تفعله الشاشة. الشاشة تُخفى إن أخفاها **كل** دور
 * يحمله المستخدم، والاستثناء الفردي (إظهار أو إخفاء) يغلب أدواره. دور «مدير النظام» لا يُخفى عنه شيء.
 */
export interface ScreenRules {
  role_hidden_screens?: Record<string, string[]>;
  user_screens?: Record<string, boolean>;
}
type ScreenSubject = Pick<MeFull, 'global_roles' | 'memberships'> & ScreenRules;

const rolesOf = (me: ScreenSubject) => [...new Set([...me.global_roles, ...me.memberships.map((m) => m.role)])];
const roleHides = (me: ScreenSubject, role: string, screen: string) => !!me.role_hidden_screens?.[role]?.includes(screen);

/**
 * شاشة الطلاب (إجابة المالك 2026-11-23): من أُخفيت عن أحد أدواره ولم يبقَ له إلا دور «المعلم»
 * رأى طلاب حلقاته فقط كأي معلم ('own')؛ وإن لم يبقَ له دور لم يرها، وإلا رآها كاملة.
 */
export function studentsView(me: ScreenSubject): 'full' | 'own' | 'none' {
  const own = me.user_screens?.students;
  if (own !== undefined) return own ? 'none' : 'full';
  const roles = rolesOf(me);
  const rest = roles.filter((r) => !roleHides(me, r, 'students'));
  if (rest.length === roles.length) return 'full';
  if (!rest.length) return 'none';
  return rest.every((r) => r === 'teacher') ? 'own' : 'full';
}

export function screenHidden(me: ScreenSubject, screen: string | null): boolean {
  if (!screen) return false;
  const own = me.user_screens?.[screen];
  if (own !== undefined) return own;
  const roles = rolesOf(me);
  return roles.length > 0 && roles.every((r) => roleHides(me, r, screen));
}

/** من يدير الصلاحيات (D160): مدير النظام ومدير الأكاديمية؛ والفرض في القاعدة (is_permissions_manager) */
export function isPermissionsManager(me: Pick<MeFull, 'global_roles'>): boolean {
  return me.global_roles.some((r) => r === 'admin' || r === 'academy_director');
}

/** نوع الحلقات الذي تنحصر فيه تبعية القارئ: مشرف التحفيظ وحده يرى التحفيظ، ومشرف الدورات وحده يرى الدورات، والبقية كل شيء */
export function sectionTypeOf(me: Pick<MeFull, 'global_roles' | 'memberships'>): 'hifz' | 'course' | null {
  const g = me.global_roles;
  if (g.some((r) => ['admin', 'academy_director', 'general_supervisor', 'secretary'].includes(r)) || me.memberships.some((m) => m.role === 'center_supervisor')) return null;
  const hifz = g.includes('hifz_supervisor');
  const courses = g.includes('courses_supervisor');
  return hifz && !courses ? 'hifz' : courses && !hifz ? 'course' : null;
}
