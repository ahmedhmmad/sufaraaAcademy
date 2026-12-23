// مرسِل ملخصات أولياء الأمور بواتساب (D146، spec/59). يستدعيه مؤقّت الخادم كل 5 دقائق (deploy/sufaraa-guardian-wa.timer)
// برمز سري في ترويسة x-cron-secret (/etc/sufaraa/guardian-wa.env)، فلا يُستدعى من الخارج. يحجز ما حان موعده بحد أقصى
// للدورة، ويرسله دفعة واحدة عبر SendWhats، ويسجل النتيجة.
import { timingSafeEqual } from 'node:crypto';
import { NextResponse } from 'next/server';
import { guardianText, type GuardianPayload } from '@/lib/guardian-message';
import { createAdminClient } from '@/lib/server/admin-client';
import { sendBatch, sendWhatsConfig } from '@/lib/server/sendwhats';
import { sendStaffWa } from '@/lib/server/staff-wa';

export const runtime = 'nodejs';
export const maxDuration = 60;

function authorized(request: Request): boolean {
  const secret = process.env.GUARDIAN_WA_CRON_SECRET?.trim();
  const got = request.headers.get('x-cron-secret') ?? '';
  if (!secret || secret.length < 24) return false;
  const a = Buffer.from(secret);
  const b = Buffer.from(got);
  return a.length === b.length && timingSafeEqual(a, b);
}

export async function POST(request: Request) {
  if (!authorized(request)) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  const cfg = sendWhatsConfig();
  if (!cfg) return NextResponse.json({ code: 'invalid_state', details: { reason: 'whatsapp_not_configured' } }, { status: 503 });

  const admin = createAdminClient();
  // رسائل الطاقم في مسار الاختبار والشهادات (spec/121) على المؤقّت نفسه؛ وتعذّرها لا يوقف ملخصات الأولياء
  const staff = await sendStaffWa(admin, cfg);
  const batch = `G${Date.now().toString(36)}-${crypto.randomUUID().slice(0, 8)}`;
  const { data, error } = await admin.rpc('admin_guardian_wa_claim', { p_batch: batch });
  if (error) return NextResponse.json({ code: 'internal', message: error.message }, { status: 500 });
  const items = (data ?? []) as (GuardianPayload & { id: string; phone: string })[];
  if (!items.length) return NextResponse.json({ batch: null, sent: 0, staff });

  const res = await sendBatch(cfg, batch, items.map((i) => ({ externalId: i.id, phone: i.phone, text: guardianText(i) })));
  const { error: rErr } = await admin.rpc('admin_guardian_wa_result', { p_batch: batch, p_rejected: res.ok ? res.rejected : [], p_error: res.ok ? null : res.error });
  if (rErr) return NextResponse.json({ code: 'internal', message: rErr.message }, { status: 500 });
  if (!res.ok) return NextResponse.json({ code: 'invalid_state', details: { reason: 'whatsapp_unavailable', error: res.error } }, { status: 502 });
  return NextResponse.json({ batch, sent: items.length - res.rejected.length, rejected: res.rejected.length, staff });
}
