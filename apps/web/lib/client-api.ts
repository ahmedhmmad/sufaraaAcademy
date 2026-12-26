'use client';
// استدعاءات المتصفح: RPC (بجلسة المستخدم) و Admin API، مع ترجمة الأخطاء إلى العربية.
import { MESSAGE_AR, PERMISSION_AR, REASON_AR, type ErrorCode } from '@/lib/errors';
import { createSupabaseBrowser } from '@/lib/supabase/client';

export interface Failure {
  ok: false;
  code: string;
  /** صف الملف الذي رفضه الخادم (details.row) إن ذكره */
  row?: number;
  message: string;
}
export type Result<T> = { ok: true; data: T } | Failure;

// أسماء الحقول التي يذكرها الخادم في details.fields، بالعربية
const FIELD_AR: Record<string, string> = {
  full_name: 'الاسم الكامل', name: 'الاسم', username: 'اسم المستخدم', email: 'البريد الإلكتروني', phone: 'رقم الجوال', whatsapp: 'رقم الواتساب',
  gender: 'الجنس', birth_date: 'تاريخ الميلاد', national_id: 'رقم الهوية', center_id: 'المركز', center: 'المركز', membership_role: 'الدور في المركز',
  role: 'الدور', global_roles: 'المناصب العامة', guardian_of: 'الأبناء', marital_status: 'الحالة الاجتماعية', residence: 'مكان السكن',
  qualification: 'المؤهل', specialization: 'التخصص', monthly_reward: 'المكافأة الشهرية', work_start: 'بداية الدوام', work_end: 'نهاية الدوام',
  annual_leave_days: 'أيام الإجازة السنوية', used_leave_days: 'أيام الإجازة المستخدمة', quran_memorized_parts: 'الأجزاء المحفوظة',
  quran_mastered_parts: 'الأجزاء المتقنة', job_roles: 'المهام', relation: 'صلة القرابة', age_group: 'الفئة العمرية', ahkam_courses: 'دورات الأحكام',
  password: 'كلمة المرور', new_password: 'كلمة المرور الجديدة', current_password: 'كلمة المرور الحالية', start_date: 'تاريخ البداية',
  end_date: 'تاريخ النهاية', plan_end_date: 'تاريخ النهاية المتوقع', valid_from: 'تاريخ البداية', valid_to: 'تاريخ النهاية', capacity: 'السعة',
  curriculum: 'الكتاب المقرر', schedule_note: 'الموعد', location: 'المكان', meeting_link: 'رابط اللقاء', group_link: 'رابط المجموعة',
  supervisor_name: 'اسم المشرف', code: 'الرمز', country: 'البلد', currency: 'العملة', timezone: 'المنطقة الزمنية', title: 'العنوان', body: 'النص',
  account: 'الصندوق أو الحساب', reference: 'مرجع الرصيد', amount: 'المبلغ', date: 'التاريخ', work_date: 'التاريخ', period: 'الشهر', description: 'الوصف', note: 'الملاحظة', reason: 'السبب',
  week: 'الأسبوع', works: 'الأعمال المنجزة (العمل مطلوب في كل صف)', next_steps: 'بنود المتابعة', facts: 'أرقام التقرير', facts_consistency: 'الأرقام (الحضور لا يزيد على المسجَّل، ولا «سجّلت» على النشطة)',
  meetings_count: 'عدد اللقاءات', week_lessons: 'الدروس المنجزة خلال الأسبوع', lessons_done: 'الأنشطة والإنجازات', attendance: 'أيام الحضور', absence: 'أيام الغياب', surah: 'السورة',
  teacher: 'المعلم', to_center: 'المركز الجديد', website: 'الموقع الإلكتروني', group_note: 'الاسم الفرعي', type: 'النوع', kind: 'النوع', status: 'الحالة', score: 'الدرجة', grade: 'التقدير',
};

export function describe(code: string, details: Record<string, unknown> | undefined): string {
  const reason = typeof details?.reason === 'string' ? details.reason : undefined;
  if (reason && REASON_AR[reason]) return REASON_AR[reason];
  const permission = typeof details?.permission === 'string' ? details.permission : undefined;
  if (code === 'forbidden' && permission && PERMISSION_AR[permission]) return PERMISSION_AR[permission];
  if (code === 'validation_failed' && Array.isArray(details?.fields) && details.fields.includes('quarters')) {
    return typeof details?.max === 'number' ? `المقدار يجب أن يكون بين ربع صفحة و${(details.max as number) / 4} صفحة` : 'المقدار غير صالح';
  }
  if (code === 'validation_failed' && Array.isArray(details?.fields) && details.fields.includes('carry_quarters')) {
    return `الفائض المرحَّل لا يتجاوز ${(details.max as number) / 4} صفحة`;
  }
  // «البيانات غير صالحة» تسمّي الحقول (طلب المالك 2026-11-18): لا رسالة عامة لا يُعرف منها ما الخطأ
  if (code === 'validation_failed' && Array.isArray(details?.fields) && details.fields.length) {
    const names = [...new Set((details.fields as unknown[]).map((f) => FIELD_AR[String(f).split('.')[0]!] ?? null).filter(Boolean))] as string[];
    if (names.length) {
      const phone = (details.fields as unknown[]).some((f) => /phone|whatsapp/.test(String(f)));
      const user = (details.fields as unknown[]).some((f) => String(f) === 'username');
      return `تحقق من: ${names.join('، ')}${phone ? ' (رقم الجوال مثل 0599123456 أو 00970599123456)' : ''}${user ? ' (اسم المستخدم: أحرف إنجليزية صغيرة وأرقام والنقطة، من 4 إلى 30)' : ''}`;
    }
  }
  if (code === 'conflict') {
    const field = details?.field;
    if (field === 'name' || field === 'name_or_code') return 'الاسم أو الرمز مستخدم بالفعل';
    if (field === 'username') return 'اسم المستخدم محجوز لحساب آخر، اختر اسماً غيره';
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
  // «عرض ك» (spec/118): المعاملة للقراءة فقط
  if (error.code === '25006') return { ok: false, code: 'forbidden', message: REASON_AR.view_as_read_only! };
  // قيمة غير صالحة لنوعها (مثل معرّف فارغ) أو قيد تحقق: خطأ إدخال لا «خطأ غير متوقع»
  const code =
    error.code === 'P0001' ? error.message : error.code === '42501' ? 'forbidden' : ['22P02', '23514', '23502', '22007', '22008'].includes(error.code) ? 'validation_failed' : 'internal';
  return { ok: false, code, message: describe(code, details), ...(typeof details?.row === 'number' ? { row: details.row } : {}) };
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

/** رقم الهوية المشفر (D82): يُرسل إلى خادم التطبيق ليُشفَّر هناك (لا يمر بـ RPC). id معرّف الحساب أو الطالب؛ null يمسح. */
/** D228: حفظ هوية طالب «بيانات ناقصة» يكمل حسابه: اسم المستخدم الجديد وكلمة البداية (تُعرض مرة واحدة) */
export interface CompletedIdentity { username: string; temporary_password: string }
export interface SwitchedLogin { username: string; old_username: string | null }
export async function saveNationalId(id: string, value: string | null, switchLogin = false): Promise<Result<{ saved: boolean; last4: string | null; identity?: CompletedIdentity; switched?: SwitchedLogin }>> {
  const { data } = await createSupabaseBrowser().auth.getSession();
  const token = data.session?.access_token;
  if (!token) return { ok: false, code: 'unauthenticated', message: MESSAGE_AR.unauthenticated };
  const res = await fetch(`/api/v1/people/${id}/national-id`, {
    method: 'PUT',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` },
    body: JSON.stringify({ national_id: value, ...(switchLogin ? { switch_login: true } : {}) }),
  });
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (res.ok) return { ok: true, data: json as { saved: boolean; last4: string | null; identity?: CompletedIdentity; switched?: SwitchedLogin } };
  const code = typeof json.code === 'string' ? json.code : 'internal';
  return { ok: false, code, message: describe(code, (json.details ?? {}) as Record<string, unknown>) };
}

/**
 * رقم الهوية بعد حفظ نموذج (D82): رقم جديد يُحفظ مشفراً؛ ومن يرى الرقم كاملاً (full) يمسحه بتفريغ الحقل؛
 * والفراغ أو القيمة نفسها لا يمسان شيئاً (من يراه مقنَّعاً لا يمسحه). null = لا حاجة لطلب.
 */
export async function saveNationalIdChange(id: string, typed: string, full: boolean, current: string | null, switchLogin = false) {
  const nid = typed.trim();
  if (nid && nid !== (full ? (current ?? '') : '')) return saveNationalId(id, nid, switchLogin);
  if (!nid && full && current) return saveNationalId(id, null);
  return null;
}

/** واتساب آلي لمستلمي كتاب (D133): mode new لمن لم تُرسل له رسالة، وpending لمن لم يُقرّ؛ وGET يحدّث الحالات */
export async function letterWhatsapp(id: string, mode: 'new' | 'pending'): Promise<Result<{ recipients: number; queued: number; rejected: number }>> {
  const res = await fetch(`/api/v1/letters/${id}/whatsapp`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ mode }) });
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (res.ok) return { ok: true, data: json as { recipients: number; queued: number; rejected: number } };
  const code = typeof json.code === 'string' ? json.code : 'internal';
  return { ok: false, code, message: describe(code, (json.details ?? {}) as Record<string, unknown>) };
}
export async function refreshLetterWhatsapp(id: string): Promise<number> {
  const res = await fetch(`/api/v1/letters/${id}/whatsapp`, { cache: 'no-store' }).catch(() => null);
  const json = res?.ok ? ((await res.json().catch(() => ({}))) as { updated?: number }) : {};
  return Number(json.updated ?? 0);
}
