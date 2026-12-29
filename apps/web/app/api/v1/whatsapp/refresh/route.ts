// «تحديث الحالات» في أرشيف الواتساب (spec/131). POST لأنه يكتب الحالات، فتمنعه معاينة «عرض ك».
import { NextResponse } from 'next/server';
import { createAdminClient } from '@/lib/server/admin-client';
import { sendWhatsConfig } from '@/lib/server/sendwhats';
import { fail, refreshStatuses, rpcFail, userRequest } from '@/lib/server/wa-messages';

export const runtime = 'nodejs';
export const maxDuration = 60;

export async function POST(request: Request) {
  const { supabase, response } = await userRequest(request);
  if (!supabase) return response;
  const { error } = await supabase.rpc('wa_templates_list'); // فحص الصلاحية
  if (error) return rpcFail(error);
  const cfg = sendWhatsConfig();
  if (!cfg) return fail(503, 'invalid_state', { reason: 'whatsapp_not_configured' });
  try {
    return NextResponse.json(await refreshStatuses(createAdminClient(), cfg));
  } catch (e) {
    console.error('wa_refresh', e instanceof Error ? e.message : e);
    return fail(500, 'internal');
  }
}
