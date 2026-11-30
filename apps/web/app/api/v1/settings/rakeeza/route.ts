// مفتاح التكامل مع الركيزة (D230، spec/93 §2): PUT يشفّر المفتاح هنا ويحفظه بجلسة المستخدم (settings.rakeeza في القاعدة)،
// وDELETE يحذفه، وPOST «اختبار الاتصال» (export_ping) بالمفتاح المحفوظ. المفتاح لا يُعاد للمتصفح أبداً.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { decryptRakeezaKey, encryptRakeezaKey, normalizeIntegrationKey, rakeezaClient, rakeezaMessage } from '@/lib/server/rakeeza';
import { createSupabaseServer } from '@/lib/supabase/server';

export const runtime = 'nodejs';
const NO_STORE = { 'cache-control': 'private, no-store' };
const fail = (status: number, code: string, message_ar: string) => NextResponse.json({ code, message_ar }, { status, headers: NO_STORE });
const rpcFail = (e: { message: string }) =>
  e.message === 'forbidden' ? fail(403, 'forbidden', 'التكامل مع الركيزة للمدير (صلاحية «التكامل مع الركيزة»)') : fail(400, e.message, 'تعذّر الحفظ');

async function session() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return user ? supabase : null;
}

export async function PUT(request: Request) {
  const supabase = await session();
  if (!supabase) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const body = (await request.json().catch(() => null)) as { api_key?: unknown } | null;
  const key = typeof body?.api_key === 'string' ? normalizeIntegrationKey(body.api_key) : null;
  if (!key) return fail(400, 'validation_failed', 'الصق مفتاح التكامل كاملاً كما ولّده المدير العام في الركيزة (يبدأ بـ rkz_)');
  let sealed: { token: string; last4: string };
  try {
    sealed = encryptRakeezaKey(key);
  } catch (e) {
    console.error('[rakeeza-settings] تعذّر التشفير', e);
    return fail(500, 'internal', 'إعداد التشفير على الخادم ناقص (PII_ENCRYPTION_KEY)');
  }
  const { data, error } = await supabase.rpc('set_rakeeza_key', { p_token: sealed.token, p_last4: sealed.last4 });
  if (error) return rpcFail(error);
  return NextResponse.json(data, { headers: NO_STORE });
}

export async function DELETE() {
  const supabase = await session();
  if (!supabase) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  const { data, error } = await supabase.rpc('set_rakeeza_key', { p_token: null, p_last4: null });
  if (error) return rpcFail(error);
  return NextResponse.json(data, { headers: NO_STORE });
}

export async function POST() {
  const supabase = await session();
  if (!supabase) return fail(401, 'unauthenticated', 'سجّل الدخول أولاً');
  // الصلاحية بجلسة المستخدم أولاً، ثم المفتاح المشفَّر بـ service_role
  const { error: permError } = await supabase.rpc('get_rakeeza_settings');
  if (permError) return rpcFail(permError);
  const { data, error } = await createAdminClient().rpc('admin_rakeeza_runtime');
  if (error) return fail(500, 'internal', 'تعذّرت قراءة الإعداد');
  const rt = data as { key_enc: string | null; base_url: string | null; anon_key: string | null };
  if (!rt.key_enc || !rt.base_url || !rt.anon_key) return fail(400, 'invalid_state', 'أكمل الرابط والمفتاح العام ومفتاح التكامل واحفظها أولاً');
  let key: string;
  try {
    key = decryptRakeezaKey(rt.key_enc);
  } catch {
    return fail(500, 'internal', 'تعذّر فك المفتاح المحفوظ (تغيّر مفتاح التشفير على الخادم؟): احفظ المفتاح من جديد');
  }
  const started = Date.now();
  try {
    const r = await rakeezaClient({ baseUrl: rt.base_url, anonKey: rt.anon_key, integrationKey: key }, { maxRetries: 0 }).call<{
      ok: boolean;
      server_time: string;
      schema_version: number;
    }>('export_ping');
    return NextResponse.json({ ok: true, server_time: r.server_time, schema_version: r.schema_version, ms: Date.now() - started }, { headers: NO_STORE });
  } catch (e) {
    return NextResponse.json({ ok: false, message: rakeezaMessage(e) }, { headers: NO_STORE });
  }
}
