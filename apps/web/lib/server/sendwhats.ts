// عميل خدمة SendWhats (D133، spec/52): واجهتها الخارجية بمفتاح المؤسسة (X-Api-Key).
// الخدمة على الخادم نفسه (127.0.0.1:4100)، والمفتاح في /etc/sufaraa/sendwhats.env فقط (لا في القاعدة ولا في المتصفح).

export interface SendWhatsConfig {
  url: string;
  key: string;
}

export function sendWhatsConfig(): SendWhatsConfig | null {
  const key = process.env.SENDWHATS_API_KEY?.trim();
  if (!key) return null;
  return { url: (process.env.SENDWHATS_URL || 'http://127.0.0.1:4100').replace(/\/+$/, ''), key };
}

export interface OutMessage {
  externalId: string;
  phone: string;
  text: string;
}
export type SendResult =
  | { ok: true; queued: number; alreadyKnown: number; rejected: { externalId: string; reason: string }[] }
  | { ok: false; error: string };

const TIMEOUT_MS = 15_000;

async function call(cfg: SendWhatsConfig, path: string, init: RequestInit = {}): Promise<{ status: number; json: Record<string, unknown> }> {
  const res = await fetch(`${cfg.url}/api/v1/external${path}`, {
    ...init,
    headers: { 'content-type': 'application/json', 'x-api-key': cfg.key, ...(init.headers ?? {}) },
    signal: AbortSignal.timeout(TIMEOUT_MS),
    cache: 'no-store',
  });
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  return { status: res.status, json };
}

function errorText(json: Record<string, unknown>, status: number): string {
  const m = json.message ?? (json.error as Record<string, unknown> | undefined)?.message ?? json.error;
  return (typeof m === 'string' && m ? m : `HTTP ${status}`).slice(0, 300);
}

/** أسباب الفشل الشائعة بالعربية (تظهر للإدارة في عمود واتساب) */
export function arabicError(raw: string, status: number): string {
  if (status === 401 || status === 403) return 'مفتاح خدمة الواتساب غير صالح أو مؤسستها موقوفة';
  if (status === 409 && /whatsapp number is/i.test(raw)) return 'رقم واتساب الأكاديمية غير متصل في SendWhats (يُعاد ربطه بمسح QR)';
  if (status === 409 && /cancelled/i.test(raw)) return 'أُلغيت هذه الدفعة في SendWhats';
  return `خدمة الواتساب: ${raw}`.slice(0, 300);
}

/** دفعة رسائل (حتى 500): إعادة الإرسال بالدفعة نفسها آمنة، فما سبق استلامه لا يتكرر */
export async function sendBatch(cfg: SendWhatsConfig, batchId: string, messages: OutMessage[]): Promise<SendResult> {
  try {
    const { status, json } = await call(cfg, '/messages', { method: 'POST', body: JSON.stringify({ batchId, messages }) });
    if (status === 202 || status === 200) {
      return {
        ok: true,
        queued: Number(json.queued ?? 0),
        alreadyKnown: Number(json.alreadyKnown ?? 0),
        rejected: Array.isArray(json.rejected) ? (json.rejected as { externalId: string; reason: string }[]) : [],
      };
    }
    // 400 «لا رقم صالح في الدفعة»: كلها مرفوضة برقم غير صالح
    if (status === 400 && /valid phone/i.test(errorText(json, status))) {
      return { ok: true, queued: 0, alreadyKnown: 0, rejected: messages.map((m) => ({ externalId: m.externalId, reason: 'رقم غير صالح' })) };
    }
    return { ok: false, error: arabicError(errorText(json, status), status) };
  } catch (e) {
    return { ok: false, error: `تعذّر الاتصال بخدمة الواتساب${e instanceof Error && e.name === 'TimeoutError' ? ' (انتهت المهلة)' : ''}` };
  }
}

export interface BatchMessage {
  externalId: string;
  status: string;
  sentAt: string | null;
  deliveredAt: string | null;
  error: string | null;
}

/** حالة رسائل دفعة؛ null إن تعذّر */
export async function getBatch(cfg: SendWhatsConfig, batchId: string): Promise<BatchMessage[] | null> {
  try {
    const { status, json } = await call(cfg, `/batches/${encodeURIComponent(batchId)}`);
    if (status !== 200 || !Array.isArray(json.messages)) return null;
    return json.messages as BatchMessage[];
  } catch {
    return null;
  }
}
