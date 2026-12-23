// مرسِل رسائل الطاقم في مسار الاختبار والشهادات (D283، spec/121): يحجز ما في الصف، ويرسله عبر SendWhats، ويسجل النتيجة.
import { staffWaText, type StaffWaMessage } from '@/lib/staff-message';
import type { createAdminClient } from './admin-client';
import { sendBatch, type SendWhatsConfig } from './sendwhats';

export async function sendStaffWa(admin: ReturnType<typeof createAdminClient>, cfg: SendWhatsConfig): Promise<{ sent: number; rejected: number; error?: string }> {
  try {
    const batch = `S${Date.now().toString(36)}-${crypto.randomUUID().slice(0, 8)}`;
    const { data, error } = await admin.rpc('admin_staff_wa_claim', { p_batch: batch });
    if (error) throw new Error(error.message);
    const messages = (data ?? []) as StaffWaMessage[];
    if (!messages.length) return { sent: 0, rejected: 0 };
    const res = await sendBatch(cfg, batch, messages.map((m) => ({ externalId: m.id, phone: m.phone, text: staffWaText(m) })));
    const { error: rErr } = await admin.rpc('admin_staff_wa_result', { p_batch: batch, p_rejected: res.ok ? res.rejected : [], p_error: res.ok ? null : res.error });
    if (rErr) throw new Error(rErr.message);
    return res.ok ? { sent: messages.length - res.rejected.length, rejected: res.rejected.length } : { sent: 0, rejected: 0, error: res.error };
  } catch (e) {
    const error = e instanceof Error ? e.message : 'internal';
    console.error('staff-wa', error);
    return { sent: 0, rejected: 0, error };
  }
}
