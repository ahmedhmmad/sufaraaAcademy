// D196 (spec/83): حذف البيانات المدخلة بين تاريخين، لمدير النظام وحده. تعريفات مشتركة بين الصفحة ومسارات الخادم.

export const PURGE_KINDS = ['student_attendance', 'teacher_attendance', 'student_work', 'enrollments'] as const;
export type PurgeKind = (typeof PURGE_KINDS)[number];

export const PURGE_KIND_AR: Record<PurgeKind, { label: string; hint: string }> = {
  student_attendance: { label: 'حضور الطلاب', hint: 'سجلات حضور الطلاب وغيابهم بتاريخ اليوم' },
  teacher_attendance: { label: 'حضور المعلمين', hint: 'إقرارات حضور المعلمين بتاريخ اليوم' },
  student_work: { label: 'أعمال التسميع', hint: 'الحفظ والمراجعة والواجبات بتاريخ العمل، ثم يُعاد حساب إنجاز الطلاب المتأثرين' },
  enrollments: { label: 'سجلات التسجيل في الحلقات', hint: 'التسجيلات التي بدأت في المدة، ومعها سجل برامجها وطلبات نقلها؛ والنشط منها يُخرج الطالب من الحلقة. الحضور والأعمال تبقى إلا إن اخترتها' },
};

/** عبارة التأكيد التي يكتبها المدير (تطابق admin_purge_execute) */
export const PURGE_CONFIRM = 'حذف نهائي';
export const PURGE_MAX_DAYS = 366;

export interface PurgeParams {
  kinds: PurgeKind[];
  from: string;
  to: string;
  center: string | null;
  circle: string | null;
}

export interface PurgePreviewItem {
  kind: PurgeKind;
  count: number;
  excluded: number;
  excluded_months: string[];
  active: number;
}

export interface PurgePreview {
  items: PurgePreviewItem[];
  token: string;
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** تحقق أولي من المعاملات (والقاعدة تتحقق ثانية): رسالة الخطأ بالعربية أو null */
export function purgeParamsError(p: Partial<PurgeParams>): string | null {
  if (!Array.isArray(p.kinds) || !p.kinds.length) return 'اختر بنداً واحداً على الأقل';
  if (p.kinds.some((k) => !(PURGE_KINDS as readonly string[]).includes(k))) return 'بند غير معروف';
  if (!p.from || !p.to || !DATE_RE.test(p.from) || !DATE_RE.test(p.to)) return 'حدّد تاريخ البداية والنهاية';
  if (p.from > p.to) return 'تاريخ البداية بعد تاريخ النهاية';
  const days = (Date.parse(p.to) - Date.parse(p.from)) / 86_400_000;
  if (days > PURGE_MAX_DAYS) return 'المدة لا تتجاوز سنة واحدة';
  if (p.center && !UUID_RE.test(p.center)) return 'مركز غير صالح';
  if (p.circle && !UUID_RE.test(p.circle)) return 'حلقة غير صالحة';
  return null;
}

/** معاملات RPC بالترتيب الذي تتوقعه دوال القاعدة */
export function purgeRpcArgs(p: PurgeParams) {
  return { p_kinds: p.kinds, p_from: p.from, p_to: p.to, p_center: p.center || null, p_circle: p.circle || null };
}

/** يقرأ المعاملات من جسم طلب JSON (دون ثقة) */
export function parsePurgeParams(body: Record<string, unknown>): PurgeParams {
  const kinds = Array.isArray(body.kinds) ? (body.kinds.filter((k) => typeof k === 'string') as PurgeKind[]) : [];
  const s = (v: unknown) => (typeof v === 'string' && v.trim() ? v.trim() : null);
  return { kinds: [...new Set(kinds)], from: s(body.from) ?? '', to: s(body.to) ?? '', center: s(body.center), circle: s(body.circle) };
}
