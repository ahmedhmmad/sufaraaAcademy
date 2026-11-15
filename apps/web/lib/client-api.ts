'use client';
// استدعاءات المتصفح: RPC (بجلسة المستخدم) و Admin API، مع ترجمة الأخطاء إلى العربية.
import { MESSAGE_AR, PERMISSION_AR, REASON_AR, type ErrorCode } from '@/lib/errors';
import { createSupabaseBrowser } from '@/lib/supabase/client';

export interface Failure {
  ok: false;
  code: string;
  message: string;
}
export type Result<T> = { ok: true; data: T } | Failure;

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
  // قيمة غير صالحة لنوعها (مثل معرّف فارغ) أو قيد تحقق: خطأ إدخال لا «خطأ غير متوقع»
  const code =
    error.code === 'P0001' ? error.message : error.code === '42501' ? 'forbidden' : ['22P02', '23514', '23502', '22007', '22008'].includes(error.code) ? 'validation_failed' : 'internal';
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

/** رقم الهوية المشفر (D82): يُرسل إلى خادم التطبيق ليُشفَّر هناك (لا يمر بـ RPC). id معرّف الحساب أو الطالب؛ null يمسح. */
export async function saveNationalId(id: string, value: string | null): Promise<Result<{ saved: boolean; last4: string | null }>> {
  const { data } = await createSupabaseBrowser().auth.getSession();
  const token = data.session?.access_token;
  if (!token) return { ok: false, code: 'unauthenticated', message: MESSAGE_AR.unauthenticated };
  const res = await fetch(`/api/v1/people/${id}/national-id`, {
    method: 'PUT',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` },
    body: JSON.stringify({ national_id: value }),
  });
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (res.ok) return { ok: true, data: json as { saved: boolean; last4: string | null } };
  const code = typeof json.code === 'string' ? json.code : 'internal';
  return { ok: false, code, message: describe(code, (json.details ?? {}) as Record<string, unknown>) };
}

/**
 * رقم الهوية بعد حفظ نموذج (D82): رقم جديد يُحفظ مشفراً؛ ومن يرى الرقم كاملاً (full) يمسحه بتفريغ الحقل؛
 * والفراغ أو القيمة نفسها لا يمسان شيئاً (من يراه مقنَّعاً لا يمسحه). null = لا حاجة لطلب.
 */
export async function saveNationalIdChange(id: string, typed: string, full: boolean, current: string | null) {
  const nid = typed.trim();
  if (nid && nid !== (full ? (current ?? '') : '')) return saveNationalId(id, nid);
  if (!nid && full && current) return saveNationalId(id, null);
  return null;
}
