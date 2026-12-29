// إرسال رسائل شاشة «رسائل الواتساب» (spec/131): الرسائل محفوظة في القاعدة قبل خروجها، وتُسجَّل نتيجة كل دفعة بدور الخدمة.
import { NextResponse } from 'next/server';
import { mapPgError, REASON_AR } from '@/lib/errors';
import type { SendOutcome } from '@/lib/wa-messages';
import { createSupabaseServer } from '@/lib/supabase/server';
import type { createAdminClient } from './admin-client';
import { fetchBatch, sendBatch, type SendWhatsConfig } from './sendwhats';

export interface ClaimedMessage { id: string; phone: string; text: string; batch: string }
type Admin = Pick<ReturnType<typeof createAdminClient>, 'rpc'>;

/** يرسل الرسائل المحجوزة دفعةً دفعة. ما لم تُسجَّل نتيجته يبقى «في الانتظار» ويحسمه «تحديث الحالات». */
export async function deliver(admin: Admin, cfg: SendWhatsConfig | null, messages: ClaimedMessage[]): Promise<Omit<SendOutcome, 'no_phone' | 'duplicate'>> {
  const out = { queued: 0, rejected: 0, failed: 0, unconfirmed: 0, error: null as string | null };
  const batches = new Map<string, ClaimedMessage[]>();
  for (const m of messages) batches.set(m.batch, [...(batches.get(m.batch) ?? []), m]);
  for (const [batch, list] of batches) {
    const res = cfg
      ? await sendBatch(cfg, batch, list.map((m) => ({ externalId: m.id, phone: m.phone, text: m.text })))
      : ({ ok: false, error: 'الإرسال الآلي غير مفعّل على الخادم' } as const);
    const unconfirmed = !res.ok && 'unconfirmed' in res && !!res.unconfirmed;
    const { error } = await admin.rpc('admin_wa_result', { p_batch: batch, p_rejected: res.ok ? res.rejected : [], p_error: res.ok ? null : res.error, p_unconfirmed: unconfirmed });
    if (error) console.error('wa_result', error.message);
    if (res.ok) {
      out.rejected += res.rejected.length;
      out.queued += list.length - res.rejected.length;
    } else {
      out[unconfirmed ? 'unconfirmed' : 'failed'] += list.length;
      out.error = res.error;
    }
  }
  return out;
}

/** يسأل الخدمة عن الدفعات التي في الطريق ويسجل حالاتها. يعيد عدد ما تغيّر، وعدد ما تعذّر السؤال عنه */
export async function refreshStatuses(admin: Admin, cfg: SendWhatsConfig): Promise<{ updated: number; unreachable: number }> {
  const { data, error } = await admin.rpc('admin_wa_open_batches');
  if (error) throw new Error(error.message);
  const open = (data ?? []) as { batch: string; letter: string | null }[];
  let updated = 0;
  let unreachable = 0;
  for (let i = 0; i < open.length; i += 8) {
    const results = await Promise.all(open.slice(i, i + 8).map(async (b) => ({ b, r: await fetchBatch(cfg, b.batch) })));
    for (const { b, r } of results) {
      if (r.state === 'found') {
        const { data: n, error: e } = b.letter
          ? await admin.rpc('admin_letter_wa_sync', { p_id: b.letter, p_batch: b.batch, p_messages: r.messages })
          : await admin.rpc('admin_wa_sync', { p_batch: b.batch, p_messages: r.messages });
        if (e) throw new Error(e.message);
        updated += Number(n ?? 0);
      } else if (r.state === 'missing' && !b.letter) {
        const { error: e } = await admin.rpc('admin_wa_missing', { p_batch: b.batch });
        if (e) throw new Error(e.message);
      } else if (r.state === 'error') unreachable += 1;
    }
    // الخدمة متوقفة: لا داعي لانتظار مهلة كل دفعة
    if (results.every((x) => x.r.state === 'error')) return { updated, unreachable: open.length - i };
  }
  return { updated, unreachable };
}

export const fail = (status: number, code: string, details: Record<string, unknown> = {}) => NextResponse.json({ code, details }, { status });

export function rpcFail(error: Parameters<typeof mapPgError>[0]) {
  const e = mapPgError(error);
  const reason = typeof e.details.reason === 'string' ? REASON_AR[e.details.reason] : undefined;
  return NextResponse.json({ ...e.toJSON(), message_ar: reason ?? e.toJSON().message_ar }, { status: e.status });
}

/** جلسة المستخدم ومتن الطلب JSON، أو رد الرفض */
export async function userRequest(request: Request) {
  if (!(request.headers.get('content-type') ?? '').includes('application/json')) return { response: fail(415, 'validation_failed') };
  const supabase = await createSupabaseServer();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return { response: fail(401, 'unauthenticated') };
  return { supabase, body: (await request.json().catch(() => ({}))) as Record<string, unknown> };
}

export const uuids = (v: unknown, re: RegExp): string[] => (Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string' && re.test(x)) : []);
