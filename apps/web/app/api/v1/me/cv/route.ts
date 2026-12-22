// D277: السيرة الذاتية (اختيارية): يرفعها صاحب الحساب أو يحذفها. الهوية من الجلسة لا من الطلب، والملف على قرص الخادم كالأرشيف.
import { NextResponse } from 'next/server';
import { cvContentMatches, cvExtension, cvProblem } from '@/lib/cv-file';
import { createAdminClient } from '@/lib/server/admin-client';
import { removeArchiveFile, saveArchiveFile } from '@/lib/server/archive-files';
import { requestSession } from '@/lib/server/request-session';

export const runtime = 'nodejs';
const json = (status: number, body: Record<string, unknown>) => NextResponse.json(body, { status, headers: { 'cache-control': 'no-store' } });
const fail = (status: number, code: string, message_ar: string) => json(status, { code, message_ar });

async function owner(request: Request) {
  const { user, mfaOk } = await requestSession(request);
  if (!user) return { denied: fail(401, 'unauthenticated', 'انتهت جلستك. سجّل الدخول من جديد ثم ارفع الملف') };
  if (!mfaOk) return { denied: fail(403, 'mfa_required', 'أدخل رمز التحقق بخطوتين أولاً') };
  return { id: user.id };
}

export async function POST(request: Request) {
  const me = await owner(request);
  if (me.denied) return me.denied;
  const file = (await request.formData().catch(() => null))?.get('file');
  if (!(file instanceof File)) return fail(400, 'validation_failed', 'لم يصل الملف. اختره مرة أخرى ثم أعد الرفع');
  const problem = cvProblem(file.name, file.size);
  if (problem) return fail(400, 'validation_failed', problem);
  const ext = cvExtension(file.name);
  const bytes = Buffer.from(await file.arrayBuffer());
  if (!cvContentMatches(bytes, ext)) return fail(400, 'validation_failed', `محتوى الملف ليس ${ext.toUpperCase()} كما يدل اسمه. احفظه من جديد بصيغة PDF ثم ارفعه`);

  let key: string;
  try {
    key = await saveArchiveFile(bytes, ext);
  } catch (e) {
    console.error('[cv] تعذّر حفظ الملف', e instanceof Error ? e.message : e);
    return fail(500, 'internal', 'تعذّر حفظ الملف على الخادم. بياناتك الأخرى لم تتأثر؛ حاول لاحقاً أو أكمل بلا سيرة ذاتية');
  }
  const { data: old, error } = await createAdminClient().rpc('admin_set_staff_cv', { p_user: me.id, p_key: key, p_name: file.name.slice(-200), p_size: file.size });
  if (error) {
    await removeArchiveFile(key);
    if (error.message === 'forbidden') return fail(403, 'forbidden', 'رفع السيرة الذاتية للمعلمين والموظفين النشطين فقط');
    console.error('[cv] تعذّر تسجيل الملف', error.message);
    return fail(500, 'internal', 'وصل الملف ولم يُسجَّل. حاول لاحقاً أو أكمل بلا سيرة ذاتية');
  }
  if (typeof old === 'string') await removeArchiveFile(old);
  return json(201, { name: file.name.slice(-200) });
}

export async function DELETE(request: Request) {
  const me = await owner(request);
  if (me.denied) return me.denied;
  const { data: old, error } = await createAdminClient().rpc('admin_set_staff_cv', { p_user: me.id, p_key: null, p_name: null, p_size: null });
  if (error) return fail(error.message === 'forbidden' ? 403 : 500, error.message === 'forbidden' ? 'forbidden' : 'internal', 'تعذّر حذف السيرة الذاتية. حدّث الصفحة ثم حاول مرة أخرى');
  if (typeof old === 'string') await removeArchiveFile(old);
  return json(200, { removed: true });
}
