// D196 (spec/83): التنفيذ النهائي لحذف البيانات بين تاريخين. لمدير النظام وحده (في القاعدة)، وبكلمة مروره الآن،
// وبنسخة Excel محفوظة على الخادم، وعبارة التأكيد، وبصمة المعاينة (تُرفض إن تغيّرت البيانات بعدها).
import { NextResponse } from 'next/server';
import { PURGE_CONFIRM, parsePurgeParams, purgeParamsError, purgeRpcArgs } from '@/lib/purge';
import { purgeSnapshotExists } from '@/lib/server/purge-files';
import { verifyOwnPassword } from '@/lib/server/reauth';
import { requestSession } from '@/lib/server/request-session';

export const runtime = 'nodejs';
const fail = (status: number, code: string, message_ar: string) =>
  NextResponse.json({ code, message_ar }, { status, headers: { 'cache-control': 'no-store' } });

export async function POST(request: Request) {
  if (request.headers.get('sec-fetch-site') === 'cross-site') return fail(403, 'forbidden', 'طلب من موقع آخر');
  const { supabase, user, mfaOk } = await requestSession(request);
  if (!user) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  if (!mfaOk) return fail(403, 'mfa_required', 'أدخل رمز التحقق بخطوتين أولاً');
  const body = ((await request.json().catch(() => ({}))) ?? {}) as Record<string, unknown>;
  const params = parsePurgeParams((body.params ?? {}) as Record<string, unknown>);
  const bad = purgeParamsError(params);
  if (bad) return fail(400, 'validation_failed', bad);
  const confirm = typeof body.confirm === 'string' ? body.confirm.trim() : '';
  if (confirm !== PURGE_CONFIRM) return fail(400, 'validation_failed', `اكتب «${PURGE_CONFIRM}» للتأكيد`);
  const snapshot = typeof body.snapshot === 'string' ? body.snapshot : '';
  if (!(await purgeSnapshotExists(snapshot))) return fail(400, 'validation_failed', 'نزّل نسخة Excel أولاً');

  const pw = await verifyOwnPassword(user, typeof body.password === 'string' ? body.password : '');
  if (pw === 'rate_limited') return fail(429, 'rate_limited', 'محاولات كثيرة، انتظر قليلاً ثم أعد المحاولة');
  if (pw === 'no_email') return fail(400, 'invalid_state', 'الحساب بلا معرّف دخول');
  if (pw === 'wrong') return fail(400, 'validation_failed', 'كلمة المرور غير صحيحة');

  const { data, error } = await supabase.rpc('admin_purge_execute', {
    ...purgeRpcArgs(params),
    p_token: typeof body.token === 'string' ? body.token : '',
    p_confirm: confirm,
    p_snapshot: snapshot,
  });
  if (error) {
    if (error.message === 'forbidden') return fail(403, 'forbidden', 'هذه العملية لمدير النظام وحده');
    if (error.message === 'invalid_state' && (error.details ?? '').includes('stale_preview')) {
      return fail(409, 'stale_preview', 'تغيّرت البيانات منذ المعاينة. أعد المعاينة ونزّل نسخة جديدة ثم احذف');
    }
    return fail(400, error.message, 'تعذّر الحذف، ولم يُحذف شيء');
  }
  return NextResponse.json(data, { headers: { 'cache-control': 'no-store' } });
}
