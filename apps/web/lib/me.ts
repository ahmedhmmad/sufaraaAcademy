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
