// إعادة إرسال ما فشل (spec/131): الفاشلة وحدها، لا «غير المؤكدة»، والقاعدة تحجزها فلا يعيدها طلبان معاً.
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { sendWhatsConfig } from '@/lib/server/sendwhats';
import { deliver, rpcFail, userRequest, uuids, type ClaimedMessage } from '@/lib/server/wa-messages';
import { UUID_RE } from '@/lib/uuid';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function POST(request: Request) {
  const { supabase, body, response } = await userRequest(request);
  if (!supabase) return response;
  const ids = uuids(body.ids, UUID_RE);
  const { data, error } = await supabase.rpc('wa_retry', { p_ids: ids });
  if (error) return rpcFail(error);
  const messages = (data as { messages: ClaimedMessage[] }).messages;
  const out = await deliver(createAdminClient(), sendWhatsConfig(), messages);
  return NextResponse.json({ ...out, duplicate: false, no_phone: 0, skipped: ids.length - messages.length });
}
