// إرسال واتساب آلياً لمستلمي كتاب أو محضر عبر SendWhats (D133، spec/52)، لمن يدير الكتاب.
//   POST {mode: 'new' | 'pending'}  يحجز المستلمين بصفة المستخدم ثم يرسل الدفعة ويسجل نتيجتها
//   GET                              يحدّث حالات الرسائل التي في الطريق من SendWhats
import { NextResponse } from 'next/server';
import { withHonorific } from '@/lib/honorific';
import { fillName, letterMessageTemplate } from '@/lib/letter-message';
import { createAdminClient } from '@/lib/server/admin-client';
import { getBatch, sendBatch, sendWhatsConfig } from '@/lib/server/sendwhats';
import { createSupabaseServer } from '@/lib/supabase/server';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

type Claimed = {
  id: string; kind: string; title: string; subject: string | null; ref_number: string | null; batch: string;
  recipients: { user_id: string; name: string; honorific: string | null; phone: string }[];
};

function fail(status: number, code: string, details: Record<string, unknown> = {}) {
  return NextResponse.json({ code, details }, { status });
}

function rpcFail(error: { message: string; details?: string | null }) {
  let details: Record<string, unknown> = {};
  try { details = error.details ? (JSON.parse(error.details) as Record<string, unknown>) : {}; } catch { /* نص عادي */ }
  const code = ['forbidden', 'not_found', 'invalid_state', 'validation_failed'].includes(error.message) ? error.message : 'internal';
  return fail(code === 'forbidden' ? 403 : code === 'not_found' ? 404 : code === 'internal' ? 500 : 409, code, details);
}

export async function POST(request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return fail(404, 'not_found');
  if (!(request.headers.get('content-type') ?? '').includes('application/json')) return fail(415, 'validation_failed');
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated');
  const body = (await request.json().catch(() => ({}))) as { mode?: string };
  const mode = body.mode === 'pending' ? 'pending' : 'new';

  const cfg = sendWhatsConfig();
  if (!cfg) {
    // فحص الصلاحية أولاً حتى لا يكشف المسار إعدادات الخادم لغير الإدارة
    const { error } = await supabase.rpc('letter_receipts', { p_id: id });
    if (error) return rpcFail(error);
    return fail(503, 'invalid_state', { reason: 'whatsapp_not_configured' });
  }

  const batch = `L${id.replace(/-/g, '').slice(0, 12)}-${Date.now().toString(36)}-${crypto.randomUUID().slice(0, 6)}`;
  const { data, error } = await supabase.rpc('letter_wa_claim', { p_id: id, p_mode: mode, p_batch: batch });
  if (error) return rpcFail(error);
  const c = data as Claimed;
  if (!c.recipients.length) return fail(409, 'invalid_state', { reason: 'whatsapp_no_recipients' });

  const template = letterMessageTemplate(c);
  const res = await sendBatch(cfg, batch, c.recipients.map((r) => ({ externalId: r.user_id, phone: r.phone, text: fillName(template, withHonorific(r.name, r.honorific)) })));
  const admin = createAdminClient();
  await admin.rpc('admin_letter_wa_result', { p_id: id, p_batch: batch, p_rejected: res.ok ? res.rejected : [], p_error: res.ok ? null : res.error });
  if (!res.ok) return fail(502, 'invalid_state', { reason: 'whatsapp_unavailable', error: res.error });
  return NextResponse.json({ batch, recipients: c.recipients.length, queued: res.queued + res.alreadyKnown, rejected: res.rejected.length });
}

export async function GET(_request: Request, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!UUID_RE.test(id)) return fail(404, 'not_found');
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return fail(401, 'unauthenticated');
  const { error } = await supabase.rpc('letter_receipts', { p_id: id });
  if (error) return rpcFail(error);
  const cfg = sendWhatsConfig();
  if (!cfg) return NextResponse.json({ configured: false, updated: 0 });
  const admin = createAdminClient();
  const { data: batches } = await admin.rpc('admin_letter_wa_open_batches', { p_id: id });
  let updated = 0;
  for (const b of ((batches as string[] | null) ?? []).slice(0, 10)) {
    const messages = await getBatch(cfg, b);
    if (!messages) continue;
    const { data: n } = await admin.rpc('admin_letter_wa_sync', { p_id: id, p_batch: b, p_messages: messages });
    updated += Number(n ?? 0);
  }
  return NextResponse.json({ configured: true, updated });
}
