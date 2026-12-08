// «مزامنة الآن» من صفحة التكامل مع الركيزة (D231، spec/93 §3): بصلاحية sync.rakeeza (أو settings.rakeeza)، والكتابة باسم من ضغط الزر.
// الجسم: { full?: boolean; parts?: {structure, students_new, enrollments, profile, attendance} } (spec/109) — «مزامنة كاملة»: الطلاب كاملين والحضور من أول الشهر الماضي.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { rakeezaMessage } from '@/lib/server/rakeeza';
import { ALL_PARTS, runRakeezaSync, type SyncParts } from '@/lib/server/rakeeza-sync';
import { createSupabaseServer } from '@/lib/supabase/server';

export const runtime = 'nodejs';
export const maxDuration = 300;
const NO_STORE = { 'cache-control': 'private, no-store' };

export async function POST(request: Request) {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.json({ code: 'unauthenticated', message_ar: 'سجّل الدخول أولاً' }, { status: 401, headers: NO_STORE });
  const { error: permError } = await supabase.rpc('rakeeza_sync_status');
  if (permError) {
    return NextResponse.json({ code: 'forbidden', message_ar: 'مزامنة الركيزة لمن يملك صلاحية «مزامنة الركيزة»' }, { status: 403, headers: NO_STORE });
  }
  const body = (await request.json().catch(() => null)) as { full?: unknown; parts?: unknown } | null;
  // spec/109: الأجزاء المختارة لهذا التشغيل (مفاتيح منطقية فقط)
  const parts = body?.parts && typeof body.parts === 'object'
    ? Object.fromEntries(Object.entries(body.parts as Record<string, unknown>).filter(([k, v]) => k in ALL_PARTS && typeof v === 'boolean')) as Partial<SyncParts>
    : null;
  if (parts && Object.keys(ALL_PARTS).every((k) => parts[k as keyof SyncParts] === false)) {
    return NextResponse.json({ code: 'validation_failed', message_ar: 'اختر جزءاً واحداً على الأقل للمزامنة' }, { status: 400, headers: NO_STORE });
  }
  try {
    const result = await runRakeezaSync(createAdminClient(), { trigger: 'manual', by: user.id, full: body?.full === true, parts });
    return NextResponse.json(result, { headers: NO_STORE });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    if (/rakeeza_already_running|conflict/.test(msg)) {
      return NextResponse.json({ code: 'conflict', message_ar: 'مزامنة أخرى تعمل الآن: انتظر حتى تنتهي' }, { status: 409, headers: NO_STORE });
    }
    if (/rakeeza_incomplete|invalid_state/.test(msg)) {
      return NextResponse.json({ code: 'invalid_state', message_ar: 'إعداد التكامل ناقص: يكمله المدير (الرابط والمفتاحان والمركز)' }, { status: 400, headers: NO_STORE });
    }
    console.error('[rakeeza-sync]', e);
    return NextResponse.json({ code: 'internal', message_ar: rakeezaMessage(e) }, { status: 500, headers: NO_STORE });
  }
}
