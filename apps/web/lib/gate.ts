// بوابة ما بعد الدخول: متى يُوجَّه المستخدم لتغيير كلمة المرور أو لتفعيل MFA قبل أي عمل.
// هذا توجيه للتجربة فقط؛ الفرض الفعلي في قاعدة البيانات (has_permission و must_change_password).

export interface MeSummary {
  profile: { active: boolean; must_change_password: boolean; full_name: string } | null;
  global_roles: string[];
  memberships: { center_id: string; role: string }[];
  mfa_required: boolean;
  aal: string | null;
}

export type GateTarget = '/login' | '/change-password' | '/mfa' | null;

export function gateFor(me: MeSummary | null): GateTarget {
  if (!me || !me.profile || !me.profile.active) return '/login';
  if (me.profile.must_change_password) return '/change-password';
  if (me.mfa_required && me.aal !== 'aal2') return '/mfa';
  return null;
}

export const ROLE_LABELS_AR: Record<string, string> = {
  admin: 'مدير النظام',
  general_supervisor: 'المشرف العام',
  secretary: 'السكرتير العام',
  hifz_supervisor: 'مشرف التحفيظ',
  courses_supervisor: 'مشرف الدورات',
  accountant: 'المحاسب',
  center_supervisor: 'مشرف مركز',
  teacher: 'معلم',
  staff: 'موظف',
};
