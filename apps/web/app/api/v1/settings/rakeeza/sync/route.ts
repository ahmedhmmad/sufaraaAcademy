// «مزامنة الآن» من صفحة التكامل مع الركيزة (D230، spec/93 §2): بصلاحية settings.rakeeza، والكتابة باسم من ضغط الزر.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { rakeezaMessage } from '@/lib/server/rakeeza';
import { runRakeezaSync } from '@/lib/server/rakeeza-sync';
import { createSupabaseServer } from '@/lib/supabase/server';

export const runtime = 'nodejs';
export const maxDuration = 300;
const NO_STORE = { 'cache-control': 'private, no-store' };

export async function POST() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated', message_ar: 'سجّل الدخول أولاً' }, { status: 401, headers: NO_STORE });
  const { error: permError } = await supabase.rpc('get_rakeeza_settings');
  if (permError) {
    return NextResponse.json({ code: 'forbidden', message_ar: 'التكامل مع الركيزة للمدير (صلاحية «التكامل مع الركيزة»)' }, { status: 403, headers: NO_STORE });
  }
  try {
    const result = await runRakeezaSync(createAdminClient(), { trigger: 'manual', by: user.id });
    return NextResponse.json(result, { headers: NO_STORE });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    if (/rakeeza_already_running|conflict/.test(msg)) {
      return NextResponse.json({ code: 'conflict', message_ar: 'مزامنة أخرى تعمل الآن: انتظر حتى تنتهي' }, { status: 409, headers: NO_STORE });
    }
    if (/rakeeza_incomplete|invalid_state/.test(msg)) {
      return NextResponse.json({ code: 'invalid_state', message_ar: 'أكمل الرابط والمفتاح العام ومفتاح التكامل والمركز أولاً' }, { status: 400, headers: NO_STORE });
    }
    console.error('[rakeeza-sync]', e);
    return NextResponse.json({ code: 'internal', message_ar: rakeezaMessage(e) }, { status: 500, headers: NO_STORE });
  }
}
