// «إرسال للتوقيع» (D205، D214): يسجّل الإرسال ويُشعر الموقّعين داخل الموقع، ثم يرسل لهم واتساب عبر SendWhats
// يحثّهم على التوقيع مع رابط مباشر. فشل الواتساب لا يُلغي الإرسال للتوقيع؛ يُعاد في الرد للعلم.
import { NextResponse } from 'next/server';
import { mapPgError, REASON_AR } from '@/lib/errors';
import { withHonorific } from '@/lib/honorific';
import { fillName, letterSignMessageTemplate } from '@/lib/letter-message';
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
  const res = await sendBatch(cfg, batch, r.signers.map((s) => ({ externalId: s.user_id, phone: s.phone, text: fillName(template, withHonorific(s.name, s.honorific)) })));
  if (!res.ok) return NextResponse.json({ requested: true, whatsapp: { configured: true, sent: 0, error: res.error } });
  return NextResponse.json({ requested: true, whatsapp: { configured: true, sent: res.queued + res.alreadyKnown, rejected: res.rejected.length } });
}
