// D277: تنزيل السيرة الذاتية لصاحبها ولمن يقرأ طاقم مركزه. الصلاحية في القاعدة بصفة المستخدم، والمفتاح يقرؤه الخادم وحده.
import { NextResponse } from 'next/server';
import { cvExtension } from '@/lib/cv-file';
import { createAdminClient } from '@/lib/server/admin-client';
import { ALLOWED_TYPES, INLINE_TYPES, readArchiveFile } from '@/lib/server/archive-files';
import { requestSession } from '@/lib/server/request-session';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status, headers: { 'cache-control': 'no-store' } });

export async function GET(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return fail(404, 'not_found', 'العضو غير موجود');
  const { supabase, user, mfaOk } = await requestSession(request);
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  if (!mfaOk) return fail(403, 'mfa_required', 'أدخل رمز التحقق بخطوتين أولاً');
  const { data, error } = await supabase.rpc('get_staff_cv', { p_user: id });
  if (error) return error.message === 'forbidden' ? fail(403, 'forbidden', 'لا تملك الاطلاع على السيرة الذاتية لهذا العضو') : fail(500, 'internal', 'تعذّر فتح السيرة الذاتية');
  const info = data as { name: string } | null;
  if (!info) return fail(404, 'not_found', 'لا سيرة ذاتية مرفوعة لهذا العضو');
  const { data: key } = await createAdminClient().rpc('admin_staff_cv_key', { p_user: id });
  const bytes = typeof key === 'string' ? await readArchiveFile(key).catch(() => null) : null;
  if (!bytes) return fail(404, 'not_found', 'ملف السيرة الذاتية غير موجود على الخادم. اطلب رفعه من جديد');
  const type = ALLOWED_TYPES[cvExtension(key as string)] ?? 'application/octet-stream';
  return new NextResponse(new Uint8Array(bytes), {
    headers: {
      'content-type': type,
      'content-disposition': `${INLINE_TYPES.has(type) ? 'inline' : 'attachment'}; filename*=UTF-8''${encodeURIComponent(info.name).replace(/['()*]/g, (c) => `%${c.charCodeAt(0).toString(16)}`)}`,
      'cache-control': 'private, no-store',
      'x-content-type-options': 'nosniff',
    },
  });
}
