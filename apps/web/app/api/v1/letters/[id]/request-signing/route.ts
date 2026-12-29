// «إرسال للتوقيع» (D205، D214): يسجّل الإرسال ويُشعر الموقّعين داخل الموقع، ثم يرسل لهم واتساب عبر SendWhats
// يحثّهم على التوقيع مع رابط مباشر. فشل الواتساب لا يُلغي الإرسال للتوقيع؛ يُعاد في الرد للعلم.
import { NextResponse } from 'next/server';
import { mapPgError, REASON_AR } from '@/lib/errors';
import { withHonorific } from '@/lib/honorific';
import { fillName, letterSignMessageTemplate } from '@/lib/letter-message';
import { createAdminClient } from '@/lib/server/admin-client';
import { sendBatch, sendWhatsConfig } from '@/lib/server/sendwhats';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

type Requested = {
  id: string; kind: string; title: string; subject: string | null;
  signers: { user_id: string; name: string; honorific: string | null; phone: string }[];
};

function fail(status: number, code: string, details: Record<string, unknown> = {}) {
  return NextResponse.json({ code, details }, { status });
}

export async function POST(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return fail(404, 'not_found');
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated');

  const { data, error } = await supabase.rpc('request_letter_signing', { p_id: id });
  if (error) {
    const e = mapPgError(error);
    const reason = typeof e.details.reason === 'string' ? REASON_AR[e.details.reason] : undefined;
    return NextResponse.json({ ...e.toJSON(), message_ar: reason ?? e.toJSON().message_ar }, { status: e.status });
  }
  const r = data as Requested;
  const cfg = sendWhatsConfig();
  if (!cfg) return NextResponse.json({ requested: true, whatsapp: { configured: false, sent: 0 } });
  if (!r.signers.length) return NextResponse.json({ requested: true, whatsapp: { configured: true, sent: 0 } });

  const template = letterSignMessageTemplate(r);
  const batch = `S${id.replace(/-/g, '').slice(0, 12)}-${Date.now().toString(36)}-${crypto.randomUUID().slice(0, 6)}`;
  const texts = r.signers.map((s) => ({ user_id: s.user_id, name: withHonorific(s.name, s.honorific), phone: s.phone, text: fillName(template, withHonorific(s.name, s.honorific)) }));
  // spec/131: تُسجَّل في أرشيف الواتساب قبل خروجها. وتعذّر التسجيل لا يمنع الإرسال للتوقيع
  const admin = createAdminClient();
  const { data: logged, error: logError } = await admin.rpc('admin_wa_log_sign', { p_letter: id, p_sender: user.id, p_batch: batch, p_messages: texts });
  if (logError) console.error('wa_log_sign', logError.message);
  const ids = (logged ?? {}) as Record<string, string>;
  const res = await sendBatch(cfg, batch, texts.map((t) => ({ externalId: ids[t.user_id] ?? t.user_id, phone: t.phone, text: t.text })));
  if (!logError) await admin.rpc('admin_wa_result', { p_batch: batch, p_rejected: res.ok ? res.rejected : [], p_error: res.ok ? null : res.error, p_unconfirmed: !res.ok && !!res.unconfirmed });
  if (!res.ok) return NextResponse.json({ requested: true, whatsapp: { configured: true, sent: 0, error: res.error } });
  return NextResponse.json({ requested: true, whatsapp: { configured: true, sent: res.queued + res.alreadyKnown, rejected: res.rejected.length } });
}
