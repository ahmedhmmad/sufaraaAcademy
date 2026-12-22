// بوابة ما بعد الدخول: متى يُوجَّه المستخدم لتغيير كلمة المرور، أو لإدخال رمز التحقق بخطوتين.
// D77: المصادقة الثنائية اختيارية لكل مستخدم؛ لا تُطلب إلا ممن فعّلها لحسابه (عامل موثَّق) وجلسته الحالية aal1.
// هذا توجيه للتجربة فقط؛ فرض كلمة المرور المؤقتة في قاعدة البيانات (has_permission و must_change_password).

export interface MeSummary {
  profile: { active: boolean; must_change_password: boolean; full_name: string } | null;
  global_roles: string[];
  memberships: { center_id: string; role: string }[];
  /** من me(): ثابت false منذ D77 (لا إلزام على مستوى النظام) */
  mfa_required: boolean;
  aal: string | null;
  /** المستخدم فعّل التحقق بخطوتين لحسابه ولم يُدخل الرمز في هذه الجلسة بعد */
  mfa_pending?: boolean;
  /** D277: معلم لم يؤكد بياناته بعد (أو بلا جوال أو واتساب) */
  teacher_profile_pending?: boolean;
}

export type GateTarget = '/login' | '/change-password' | '/mfa' | '/complete-profile' | null;

export function gateFor(me: MeSummary | null): GateTarget {
  if (!me || !me.profile || !me.profile.active) return '/login';
  // من فعّل التحقق بخطوتين يُدخل رمزه أولاً: تغيير كلمة المرور يتطلب حينها جلسة aal2
  if (me.mfa_pending && me.aal !== 'aal2') return '/mfa';
  if (me.profile.must_change_password) return '/change-password';
  if (me.teacher_profile_pending) return '/complete-profile';
  return null;
}

export const ROLE_LABELS_AR: Record<string, string> = {
  admin: 'مدير النظام',
  academy_director: 'مدير الأكاديمية',
  general_supervisor: 'المشرف العام',
  secretary: 'السكرتير العام',
  hifz_supervisor: 'مشرف التحفيظ',
  courses_supervisor: 'مشرف الدورات',
  accountant: 'المحاسب',
  center_supervisor: 'مشرف مركز',
  teacher: 'معلم',
  staff: 'موظف',
};
