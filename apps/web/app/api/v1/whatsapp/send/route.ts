// إرسال رسالة من شاشة «رسائل الواتساب» (spec/131). القاعدة تتحقق من المرسل ونطاقه وتملأ النص، والمعرّف يمنع الإرسال مرتين.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { sendWhatsConfig } from '@/lib/server/sendwhats';
import { deliver, fail, rpcFail, userRequest, uuids, type ClaimedMessage } from '@/lib/server/wa-messages';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function POST(request: Request) {
  const { supabase, body, response } = await userRequest(request);
  if (!supabase) return response;
  if (typeof body.id !== 'string' || !UUID_RE.test(body.id)) return fail(400, 'validation_failed');
  const { data, error } = await supabase.rpc('wa_send', {
    p_id: body.id, p_title: String(body.title ?? ''), p_audience: String(body.audience ?? ''),
    p_users: uuids(body.users, UUID_RE), p_students: uuids(body.students, UUID_RE), p_body: String(body.body ?? ''), p_days: Number(body.days ?? 7),
  });
  if (error) return rpcFail(error);
  const c = data as { duplicate: boolean; no_phone?: number; messages: ClaimedMessage[] };
  const out = await deliver(createAdminClient(), sendWhatsConfig(), c.messages);
  return NextResponse.json({ ...out, duplicate: c.duplicate, no_phone: c.no_phone ?? 0 });
}
