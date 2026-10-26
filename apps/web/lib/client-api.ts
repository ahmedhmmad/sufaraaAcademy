'use client';
// استدعاءات المتصفح: RPC (بجلسة المستخدم) و Admin API، مع ترجمة الأخطاء إلى العربية.
import { MESSAGE_AR, type ErrorCode } from '@/lib/errors';
import { createSupabaseBrowser } from '@/lib/supabase/client';

/** أسباب تفصيلية تُرجعها القاعدة في details.reason */
const REASON_AR: Record<string, string> = {
  circle_is_full: 'الحلقة ممتلئة',
  gender_mismatch: 'جنس الطالب لا يطابق جنس الحلقة',
  cross_center_enrollment: 'الطالب من مركز آخر، ولا تملك صلاحية التسجيل عبر المراكز',
  already_enrolled: 'الطالب مسجَّل في هذه الحلقة بالفعل',
  student_is_not_active: 'الطالب غير نشط',
  circle_is_not_active: 'الحلقة غير نشطة',
  user_is_not_teacher_in_circle_center: 'هذا المستخدم ليس معلماً في مركز الحلقة',
  circle_has_active_enrollments: 'أنهِ تسجيلات الحلقة النشطة قبل إيقافها',
  capacity_below_active_enrollments: 'السعة أقل من عدد المسجلين حالياً',
  circle_center_and_type_are_immutable: 'مركز الحلقة ونوعها لا يتغيران بعد الإنشاء',
  enrollment_already_ended: 'التسجيل منتهٍ بالفعل',
  course_requires_course_circle: 'الدورة تُنشأ على حلقة من نوع دورة فقط',
  student_cannot_be_own_guardian: 'لا يمكن أن يكون الطالب ولي أمر نفسه',
  country_currency_locked_after_first_student: 'لا يمكن تغيير بلد المركز وعملته بعد تسجيل أول طالب',
  'forbidden:users.create_student': 'لا تملك صلاحية إنشاء طلاب في هذا المركز',
  'forbidden:users.create_staff': 'لا تملك صلاحية إنشاء طاقم في هذا المركز',
  'forbidden:users.create_guardian': 'لا تملك صلاحية إنشاء أولياء أمور في هذا المركز',
  'forbidden:centers.assign_supervisor': 'تعيين مشرف مركز من صلاحيات الإدارة فقط',
  'forbidden:guardians.link': 'لا تملك صلاحية ربط أولياء الأمور بهذا الطالب',
  'forbidden:students.reset_password': 'لا تملك صلاحية إعادة تعيين كلمة مرور هذا الطالب',
  'forbidden:self': 'لا يمكنك تنفيذ هذا الإجراء على حسابك',
  'forbidden:rank': 'لا تملك صلاحية على هذا الحساب',
};

export interface Failure {
  ok: false;
  code: string;
  message: string;
}
export type Result<T> = { ok: true; data: T } | Failure;

function describe(code: string, details: Record<string, unknown> | undefined): string {
  const reason = typeof details?.reason === 'string' ? details.reason : undefined;
  if (reason && REASON_AR[reason]) return REASON_AR[reason];
  if (code === 'conflict') {
    const field = details?.field;
    if (field === 'name' || field === 'name_or_code') return 'الاسم أو الرمز مستخدم بالفعل';
    if (field === 'username_or_email') return 'اسم المستخدم أو البريد مستخدم بالفعل';
    if (field === 'phone') return 'رقم الجوال مستخدم بالفعل';
  }
  return (MESSAGE_AR as Record<string, string>)[code] ?? MESSAGE_AR.internal;
}

/** استدعاء RPC بجلسة المستخدم الحالية (RLS وصلاحيات القاعدة تُطبَّق كاملة). */
export async function rpc<T = unknown>(name: string, args: Record<string, unknown> = {}): Promise<Result<T>> {
  const { data, error } = await createSupabaseBrowser().rpc(name, args);
  if (!error) return { ok: true, data: data as T };
  let details: Record<string, unknown> | undefined;
  try {
    details = error.details ? (JSON.parse(error.details) as Record<string, unknown>) : undefined;
  } catch {
    details = undefined;
  }
  const code = error.code === 'P0001' ? error.message : error.code === '42501' ? 'forbidden' : 'internal';
  return { ok: false, code, message: describe(code, details) };
}

/** استدعاء Admin API: يرسل توكن الجلسة ومفتاح تكرار جديد لكل طلب. */
export async function adminApi<T = Record<string, unknown>>(path: string, body: unknown): Promise<Result<T>> {
  const { data } = await createSupabaseBrowser().auth.getSession();
  const token = data.session?.access_token;
  if (!token) return { ok: false, code: 'unauthenticated', message: MESSAGE_AR.unauthenticated };
  const res = await fetch(`/api/v1${path}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${token}`, 'idempotency-key': crypto.randomUUID() },
    body: JSON.stringify(body),
  });
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (res.ok) return { ok: true, data: json as T };
  const code = typeof json.code === 'string' ? json.code : 'internal';
  const details = (json.details ?? {}) as Record<string, unknown>;
  // تفاصيل الرفض في Admin API تأتي بصيغة details.reason = "forbidden:<صلاحية>"
  return { ok: false, code, message: describe(code, details) };
}
