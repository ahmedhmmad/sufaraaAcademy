// «توقيعي» (spec/44، D126): الموظف يرفع توقيعه أو يرسمه أو يحذفه بكلمة مروره، ويعاينه وحده.
// لا مسار يعيد توقيع شخص آخر، ولا للمدير: الهوية من الجلسة دائماً، لا من الطلب.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { readCertFile, removeCertFile, saveCertFile } from '@/lib/server/cert-files';
import { verifyOwnPassword } from '@/lib/server/reauth';
import { createSupabaseServer } from '@/lib/supabase/server';

export const runtime = 'nodejs';
const TYPES: Record<string, string> = { 'image/png': 'png', 'image/webp': 'webp', 'image/jpeg': 'jpg' };
const MIME: Record<string, string> = { png: 'image/png', webp: 'image/webp', jpg: 'image/jpeg', jpeg: 'image/jpeg' };
const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status, headers: { 'cache-control': 'no-store' } });

async function me() {
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return null;
  // من فعّل التحقق بخطوتين لا يغيّر توقيعه إلا من جلسة أدخل فيها الرمز (كتغيير كلمة المرور)
  const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  return { user, mfaOk: !aal || aal.nextLevel !== 'aal2' || aal.currentLevel === 'aal2' };
}

async function checkPassword(user: Parameters<typeof verifyOwnPassword>[0], password: string) {
  const r = await verifyOwnPassword(user, password);
  if (r === 'rate_limited') return fail(429, 'rate_limited', 'محاولات كثيرة، انتظر قليلاً ثم أعد المحاولة');
  if (r === 'no_email') return fail(400, 'invalid_state', 'الحساب بلا معرّف دخول، تواصل مع الإدارة');
  if (r === 'wrong') return fail(400, 'validation_failed', 'كلمة المرور غير صحيحة');
  return null;
}

/** معاينة توقيعي: لصاحبه فقط */
export async function GET() {
  const s = await me();
  if (!s) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const { data: key } = await createAdminClient().rpc('admin_signature_key_for_owner', { p_user: s.user.id });
  if (!key) return fail(404, 'not_found', 'لا توقيع محفوظ');
  const k = key as string;
  const bytes = await readCertFile('sig', k).catch(() => null);
  if (!bytes) return fail(404, 'not_found', 'ملف التوقيع غير موجود');
  return new NextResponse(new Uint8Array(bytes), {
    headers: { 'content-type': MIME[k.split('.').pop()!.toLowerCase()] ?? 'application/octet-stream', 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff', 'content-disposition': 'inline' },
  });
}

/** رفع أو رسم: صورة + كلمة المرور */
export async function POST(request: Request) {
  const s = await me();
  if (!s) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  if (!s.mfaOk) return fail(403, 'mfa_required', 'أدخل رمز التحقق بخطوتين أولاً');
  const form = await request.formData().catch(() => null);
  const file = form?.get('file');
  const bad = await checkPassword(s.user, String(form?.get('password') ?? ''));
  if (bad) return bad;
  if (!(file instanceof File) || file.size === 0) return fail(400, 'validation_failed', 'اختر صورة التوقيع أو ارسمه');
  if (file.size > 2 * 1024 * 1024) return fail(413, 'validation_failed', 'الصورة أكبر من 2 ميجابايت');
  const ext = TYPES[file.type];
  if (!ext) return fail(400, 'validation_failed', 'الصورة PNG أو WebP أو JPEG (يُفضَّل PNG بخلفية شفافة)');
  const bytes = new Uint8Array(await file.arrayBuffer());
  if (!looksLike(bytes, ext)) return fail(400, 'validation_failed', 'الملف ليس صورة صالحة');
  const key = await saveCertFile('sig', bytes, ext);
  const { data: old, error } = await createAdminClient().rpc('admin_set_user_signature', { p_user: s.user.id, p_key: key });
  if (error) {
    await removeCertFile('sig', key);
    return fail(error.message === 'forbidden' ? 403 : 500, error.message, error.message === 'forbidden' ? 'التوقيع للموظفين النشطين فقط' : 'تعذّر حفظ التوقيع');
  }
  await removeCertFile('sig', (old as string | null) ?? null);
  return NextResponse.json({ saved: true }, { headers: { 'cache-control': 'no-store' } });
}

/** حذف توقيعي: بكلمة المرور */
export async function DELETE(request: Request) {
  const s = await me();
  if (!s) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  if (!s.mfaOk) return fail(403, 'mfa_required', 'أدخل رمز التحقق بخطوتين أولاً');
  const body = (await request.json().catch(() => ({}))) as { password?: string };
  const bad = await checkPassword(s.user, String(body.password ?? ''));
  if (bad) return bad;
  const { data: old, error } = await createAdminClient().rpc('admin_set_user_signature', { p_user: s.user.id, p_key: null });
  if (error) return fail(error.message === 'forbidden' ? 403 : 500, error.message, 'تعذّر الحذف');
  await removeCertFile('sig', (old as string | null) ?? null);
  return NextResponse.json({ removed: true }, { headers: { 'cache-control': 'no-store' } });
}

/** بصمة بداية الملف تطابق نوعه المعلن (لا يُقبل ملف آخر بامتداد صورة) */
function looksLike(b: Uint8Array, ext: string): boolean {
  const at = (i: number, ...xs: number[]) => xs.every((x, k) => b[i + k] === x);
  if (ext === 'png') return at(0, 0x89, 0x50, 0x4e, 0x47);
  if (ext === 'jpg') return at(0, 0xff, 0xd8, 0xff);
  if (ext === 'webp') return at(0, 0x52, 0x49, 0x46, 0x46) && at(8, 0x57, 0x45, 0x42, 0x50);
  return false;
}
