// «عرض ك» (spec/118): مدير النظام يعاين الموقع كما يراه موظف، للقراءة فقط.
// الكوكي يحمل معرّف جلسة المعاينة وحده (لا هوية ولا صلاحية): القاعدة تتحقق من صاحبها ومدتها في كل طلب (public.pre_request).
// وهو بلا مدة عمداً: المدة (ساعة) في القاعدة، فالمعاينة المنتهية تُرفض ولا تتحول صامتةً إلى كتابة بحساب المدير.
export const VIEW_AS_COOKIE = 'view_as';
/** دور الموظف المختار داخل المعاينة (لمن له أكثر من دور)، منفصل عن دور المدير المحفوظ */
export const VIEW_AS_ROLE_COOKIE = 'view_as_role';
export const VIEW_AS_HEADER = 'x-view-as';
export const VIEW_AS_EXIT = '/view-as/exit';
export const VIEW_AS_READ_ONLY = 'وضع المعاينة: لا يمكن الحفظ أو التعديل. ارجع إلى صفحتك أولاً';

const READ_METHODS = new Set(['GET', 'HEAD', 'OPTIONS']);

/**
 * هل يُمنع الطلب أثناء المعاينة؟ مسارات /api قد تستعمل مفتاح الخدمة الذي لا تصله قاعدة القراءة فقط، فيُمنع كل ما ليس قراءة،
 * ومعه بيانات صاحب الحساب وحده: توقيعه (لا تراه الإدارة، D126) وملفاته، ورقم الهوية (قراءته تُسجَّل باسم قارئها).
 */
export function blockedInViewAs(method: string, path: string): boolean {
  if (!READ_METHODS.has(method.toUpperCase())) return true;
  return /^\/api\/v1\/me(\/|$)/.test(path) || /^\/api\/v1\/people\/[^/]+\/national-id$/.test(path)
    // قراءة تحدّث حالات الإرسال بمفتاح الخدمة
    || /^\/api\/v1\/letters\/[^/]+\/whatsapp$/.test(path);
}

/** في المتصفح: خدمة الدخول (/auth/v1) تعمل بحساب المدير، فلا يمر منها في المعاينة إلا القراءة وتجديد الجلسة والخروج */
export function authBlockedInViewAs(method: string, url: string): boolean {
  if (READ_METHODS.has(method.toUpperCase())) return false;
  const path = new URL(url, 'http://localhost').pathname;
  return /\/auth\/v1\//.test(path) && !/\/auth\/v1\/(token|logout)$/.test(path);
}
