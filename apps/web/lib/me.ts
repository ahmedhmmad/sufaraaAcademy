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
 * D159: شاشات تُخفى بحسب الدور (العرض والتنقل فقط؛ الصلاحيات في القاعدة باقية كما هي حتى لا تنكسر
 * الاختبارات والشهادات والحلقات التي تقرأ الطلاب). screenHidden: تُخفى إن أخفاها **كل** دور يحمله المستخدم؛
 * وشاشة الطلاب بالتفصيل في studentsView.
 */
export const ROLE_HIDDEN_SCREENS: Record<string, readonly string[]> = {
  secretary: ['students'],
};

/**
 * D159 (إجابة المالك 2026-11-23): شاشة الطلاب لمن أُخفيت عن أحد أدواره: إن لم يبقَ له إلا دور «المعلم»
 * رأى طلاب حلقاته فقط كأي معلم ('own')، وإن لم يبقَ له دور رآها كاملة أو لم يرها.
 */
export function studentsView(me: Pick<MeFull, 'global_roles' | 'memberships'>): 'full' | 'own' | 'none' {
  const roles = [...me.global_roles, ...me.memberships.map((m) => m.role)];
  const rest = roles.filter((r) => !ROLE_HIDDEN_SCREENS[r]?.includes('students'));
  if (rest.length === roles.length) return 'full';
  if (!rest.length) return 'none';
  return rest.every((r) => r === 'teacher') ? 'own' : 'full';
}

export function screenHidden(me: Pick<MeFull, 'global_roles' | 'memberships'>, screen: string): boolean {
  const roles = [...me.global_roles, ...me.memberships.map((m) => m.role)];
  return roles.length > 0 && roles.every((r) => ROLE_HIDDEN_SCREENS[r]?.includes(screen));
}

/** نوع الحلقات الذي تنحصر فيه تبعية القارئ: مشرف التحفيظ وحده يرى التحفيظ، ومشرف الدورات وحده يرى الدورات، والبقية كل شيء */
export function sectionTypeOf(me: Pick<MeFull, 'global_roles' | 'memberships'>): 'hifz' | 'course' | null {
  const g = me.global_roles;
  if (g.some((r) => ['admin', 'academy_director', 'general_supervisor', 'secretary'].includes(r)) || me.memberships.some((m) => m.role === 'center_supervisor')) return null;
  const hifz = g.includes('hifz_supervisor');
  const courses = g.includes('courses_supervisor');
  return hifz && !courses ? 'hifz' : courses && !hifz ? 'course' : null;
}
