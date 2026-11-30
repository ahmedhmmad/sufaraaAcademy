// عميل واجهة تصدير الركيزة (D230، spec/93؛ العقد schema_version 2): قراءة فقط، POST إلى /rest/v1/rpc/<name>
// بترويسات apikey وAuthorization (مفتاح anon العام لمشروعهم) وx-integration-key (مفتاح التكامل rkz_…).
// مفتاح التكامل يُشفَّر هنا بمفتاح فرعي من PII_ENCRYPTION_KEY (كمفتاح الذكاء D225) فلا يلزم سرّ جديد، ولا يعود للمتصفح. خادم فقط.
import { createHmac } from 'node:crypto';
import { decryptPii, encryptPii, hashNationalId, lastFour } from './pii';

function rakeezaKey(raw = process.env.PII_ENCRYPTION_KEY): string {
  if (!raw) throw new Error('PII_ENCRYPTION_KEY مفقود');
  const k = Buffer.from(raw, 'base64');
  if (k.length !== 32) throw new Error('PII_ENCRYPTION_KEY يجب أن يكون 32 بايت (base64)');
  return createHmac('sha256', k).update('rakeeza-integration-key:v1').digest().toString('base64');
}

/** يطبّع المفتاح المُلصق: بلا مسافات أو علامات اتجاه خفية، ويبدأ بـ rkz_ (العقد §1). */
export function normalizeIntegrationKey(input: string): string | null {
  const v = input.replace(/[\s‎‏‪-‮⁦-⁩]/g, '');
  return /^rkz_[\x21-\x7e]{16,300}$/.test(v) ? v : null;
}

export function encryptRakeezaKey(plain: string, rawKey?: string): { token: string; last4: string } {
  return { token: encryptPii(plain, rakeezaKey(rawKey)), last4: plain.slice(-4) };
}

export function decryptRakeezaKey(token: string, rawKey?: string): string {
  return decryptPii(token, rakeezaKey(rawKey));
}

export interface RakeezaConfig {
  baseUrl: string;
  anonKey: string;
  integrationKey: string;
}

/** خطأ من واجهتهم: status = HTTP، وcode = PT401/PT403/PT429/PT400 (العقد §1). */
export class RakeezaError extends Error {
  constructor(
    readonly status: number,
    readonly code: string | null,
    message: string,
  ) {
    super(message);
  }
  /** 401/403: المفتاح خاطئ أو ملغى أو بلا نطاق، فيوقف التشغيل كله (العقد §4) */
  get fatal(): boolean {
    return this.status === 401 || this.status === 403;
  }
}

export function rakeezaMessage(e: unknown): string {
  if (e instanceof RakeezaError) {
    if (e.status === 401) return 'مفتاح التكامل مفقود أو خاطئ (401): الصق المفتاح من جديد';
    if (e.status === 403) return 'مفتاح التكامل ملغى أو لا يملك نطاق هذه البيانات (403): راجع المدير العام في الركيزة';
    if (e.status === 429) return 'تجاوز حد الطلبات في الركيزة (429) بعد إعادة المحاولة';
    if (e.status === 400) return `طلب غير مقبول عند الركيزة (400): ${e.message}`;
    return `تعذّر الاتصال بالركيزة (${e.status || 'شبكة'}): ${e.message}`;
  }
  return e instanceof Error ? e.message : String(e);
}

export interface ClientDeps {
  fetch?: typeof fetch;
  sleep?: (ms: number) => Promise<void>;
  /** أقصى إعادة محاولة عند 429 (كل مرة بعد دقيقة) */
  maxRetries?: number;
}

export function rakeezaClient(cfg: RakeezaConfig, deps: ClientDeps = {}) {
  const doFetch = deps.fetch ?? fetch;
  const sleep = deps.sleep ?? ((ms: number) => new Promise<void>((r) => setTimeout(r, ms)));
  const maxRetries = deps.maxRetries ?? 3;

  async function call<T>(name: string, body: Record<string, unknown> = {}): Promise<T> {
    for (let attempt = 0; ; attempt++) {
      let res: Response;
      try {
        res = await doFetch(`${cfg.baseUrl}/rest/v1/rpc/${name}`, {
          method: 'POST',
          headers: {
            apikey: cfg.anonKey,
            Authorization: `Bearer ${cfg.anonKey}`,
            'x-integration-key': cfg.integrationKey,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify(body),
          signal: AbortSignal.timeout(60_000),
        });
      } catch (e) {
        throw new RakeezaError(0, null, e instanceof Error ? e.message : 'network');
      }
      if (res.ok) return (await res.json()) as T;
      const err = (await res.json().catch(() => ({}))) as { code?: string; message?: string };
      if (res.status === 429 && attempt < maxRetries) {
        await sleep(60_000);
        continue;
      }
      throw new RakeezaError(res.status, err.code ?? null, err.message ?? res.statusText);
    }
  }

  /** كل الصفحات بالمؤشر حتى has_more = false (العقد §2) */
  async function all<T>(name: string, body: Record<string, unknown>, onPage?: (items: T[]) => Promise<void>): Promise<{ items: T[]; serverTime: string | null }> {
    const out: T[] = [];
    let cursor: string | null = null;
    let serverTime: string | null = null;
    for (let page = 0; page < 10_000; page++) {
      const r: Page<T> = await call<Page<T>>(name, cursor ? { ...body, p_cursor: cursor } : body);
      serverTime = r.server_time ?? serverTime;
      if (onPage) await onPage(r.items);
      else out.push(...r.items);
      if (!r.has_more || !r.next_cursor) break;
      cursor = r.next_cursor;
    }
    return { items: out, serverTime };
  }

  return { call, all };
}

interface Page<T> {
  items: T[];
  has_more: boolean;
  next_cursor: string | null;
  server_time?: string;
}

// ── أشكال العقد ──
export interface RkTeacher {
  id: string;
  full_name: string;
  phone: string | null;
  active: boolean;
  updated_at: string;
  deleted: boolean;
}
export interface RkStudent {
  id: string;
  full_name: string;
  national_id: string | null;
  birth_date: string | null;
  gender: 'male' | 'female' | null;
  phone: string | null;
  guardian_name: string | null;
  guardian_phone: string | null;
  enrollments: { id: string; program_id: string; section_id: string; status: string; enrolled_at: string | null; ended_at: string | null; reason: string | null }[];
  extra: Record<string, unknown>;
  updated_at: string;
  deleted: boolean;
  merged_into: string | null;
}

/**
 * الطالب كما يُمرَّر لقاعدتنا: الهوية لا تخرج نصاً، بل بصمتها (للمطابقة) ومشفّرها وآخر 4 أرقام،
 * واسم الدخول = الهوية إن كانت 9 أو 14 رقماً (D170)، وإلا null فيذهب للمراجعة لا للإنشاء.
 */
export function studentForDb(s: RkStudent, rawKey?: string): Record<string, unknown> {
  const { national_id, ...rest } = s;
  const digits = (national_id ?? '').replace(/[\s\-_.]/g, '').replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)));
  const valid = /^\d{5,20}$/.test(digits);
  return {
    ...rest,
    id_hash: valid ? hashNationalId(digits, rawKey) : null,
    id_enc: valid ? encryptPii(digits, rawKey) : null,
    id_last4: valid ? lastFour(digits) : null,
    username: /^(\d{9}|\d{14})$/.test(digits) ? digits : null,
  };
}

/** p_updated_since: آخر قيمة مطروحاً منها 5 دقائق (العقد §2: السجل يأخذ وقت بداية معاملته) */
export function sinceWithOverlap(iso: string | undefined | null): string | null {
  if (!iso) return null;
  const t = Date.parse(iso);
  return Number.isFinite(t) ? new Date(t - 5 * 60_000).toISOString() : null;
}

/** أكبر updated_at في دفعة (لحفظه مؤشراً) */
export function maxUpdatedAt(items: { updated_at?: string | null }[], prev: string | null): string | null {
  let best = prev ? Date.parse(prev) : -Infinity;
  let out = prev;
  for (const i of items) {
    const t = i.updated_at ? Date.parse(i.updated_at) : NaN;
    if (Number.isFinite(t) && t > best) {
      best = t;
      out = i.updated_at as string;
    }
  }
  return out;
}

export function chunks<T>(xs: T[], n: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < xs.length; i += n) out.push(xs.slice(i, i + n));
  return out;
}
