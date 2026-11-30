import { describe, expect, it, vi } from 'vitest';
import {
  decryptRakeezaKey,
  encryptRakeezaKey,
  maxUpdatedAt,
  normalizeIntegrationKey,
  rakeezaClient,
  RakeezaError,
  rakeezaMessage,
  sinceWithOverlap,
  studentForDb,
  type RkStudent,
} from './rakeeza';

const RAW = Buffer.alloc(32, 7).toString('base64');
const cfg = { baseUrl: 'https://abc.supabase.co', anonKey: 'anon-public-key-123456', integrationKey: 'rkz_secret_integration_key' };
const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

describe('مفتاح التكامل', () => {
  it('يطبّع المُلصق ويرفض ما لا يبدأ بـ rkz_', () => {
    expect(normalizeIntegrationKey('  rkz_abcdefghijklmnop1234‏ ')).toBe('rkz_abcdefghijklmnop1234');
    expect(normalizeIntegrationKey('sk-or-v1-abcdefghijklmnop')).toBeNull();
    expect(normalizeIntegrationKey('rkz_short')).toBeNull();
  });
  it('يُشفَّر ويُفك بمفتاح فرعي (لا يصلح لفك غيره)', () => {
    const { token, last4 } = encryptRakeezaKey('rkz_abcdefghijklmnop1234', RAW);
    expect(token).toMatch(/^v1:/);
    expect(token).not.toContain('rkz_');
    expect(last4).toBe('1234');
    expect(decryptRakeezaKey(token, RAW)).toBe('rkz_abcdefghijklmnop1234');
    expect(() => decryptRakeezaKey(token, Buffer.alloc(32, 9).toString('base64'))).toThrow();
  });
});

describe('العميل', () => {
  it('يرسل الترويسات الأربع إلى /rest/v1/rpc/<name>', async () => {
    const fetch = vi.fn(async () => json(200, { ok: true, server_time: 't', schema_version: 2 }));
    await rakeezaClient(cfg, { fetch }).call('export_ping');
    const [url, init] = fetch.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe('https://abc.supabase.co/rest/v1/rpc/export_ping');
    expect(init.method).toBe('POST');
    expect(init.headers).toMatchObject({
      apikey: cfg.anonKey,
      Authorization: `Bearer ${cfg.anonKey}`,
      'x-integration-key': cfg.integrationKey,
      'Content-Type': 'application/json',
    });
  });

  it('يتبع المؤشر حتى has_more = false', async () => {
    const bodies: unknown[] = [];
    const fetch = vi.fn(async (_u: string, init: RequestInit) => {
      const b = JSON.parse(String(init.body)) as { p_cursor?: string };
      bodies.push(b);
      return b.p_cursor
        ? json(200, { items: [{ id: 2 }], has_more: false, next_cursor: null, server_time: 's2' })
        : json(200, { items: [{ id: 1 }], has_more: true, next_cursor: 'C1', server_time: 's1' });
    });
    const r = await rakeezaClient(cfg, { fetch: fetch as unknown as typeof globalThis.fetch }).all('export_students', { p_limit: 200 });
    expect(r.items).toEqual([{ id: 1 }, { id: 2 }]);
    expect(bodies).toEqual([{ p_limit: 200 }, { p_limit: 200, p_cursor: 'C1' }]);
  });

  it('429: ينتظر دقيقة ويعيد، ثم يفشل بعد المحاولات', async () => {
    const sleep = vi.fn(async () => {});
    const fetch = vi.fn(async () => json(429, { code: 'PT429', message: 'rate' }));
    const err = await rakeezaClient(cfg, { fetch, sleep, maxRetries: 2 }).call('export_ping').catch((e) => e);
    expect(fetch).toHaveBeenCalledTimes(3);
    expect(sleep).toHaveBeenCalledWith(60_000);
    expect(err).toBeInstanceOf(RakeezaError);
    expect((err as RakeezaError).fatal).toBe(false);
  });

  it('401/403 خطأ موقف برسالة عربية', async () => {
    const fetch = vi.fn(async () => json(401, { code: 'PT401', message: 'invalid integration key' }));
    const err = (await rakeezaClient(cfg, { fetch }).call('export_ping').catch((e) => e)) as RakeezaError;
    expect(err.fatal).toBe(true);
    expect(err.code).toBe('PT401');
    expect(rakeezaMessage(err)).toContain('مفتاح التكامل');
  });
});

describe('الطالب إلى القاعدة', () => {
  const base: RkStudent = {
    id: 's1', full_name: 'محمد علي', national_id: '29801011234567', birth_date: null, gender: 'male', phone: '00201001234567',
    guardian_name: null, guardian_phone: null, enrollments: [], extra: {}, updated_at: '2026-11-29T00:00:00Z', deleted: false, merged_into: null,
  };
  it('الهوية لا تخرج نصاً: بصمة ومشفَّر وآخر 4، واسم الدخول للـ14 رقماً', () => {
    const r = studentForDb(base, RAW);
    expect(r).not.toHaveProperty('national_id');
    // اسم الدخول = الهوية (D170) ولا موضع غيره لها نصاً
    const { username: _u, ...rest } = r;
    expect(JSON.stringify(rest)).not.toContain('29801011234567');
    expect(r.username).toBe('29801011234567');
    expect(r.id_last4).toBe('4567');
    expect(r.id_hash).toMatch(/^[0-9a-f]{64}$/);
    expect(String(r.id_enc)).toMatch(/^v1:/);
  });
  it('هوية بطول آخر (10 أرقام): بصمة للمطابقة بلا اسم دخول (تذهب للمراجعة لا للإنشاء)', () => {
    const r = studentForDb({ ...base, national_id: '1122334455' }, RAW);
    expect(r.username).toBeNull();
    expect(r.id_hash).toMatch(/^[0-9a-f]{64}$/);
  });
  it('بلا هوية: لا بصمة ولا اسم دخول', () => {
    const r = studentForDb({ ...base, national_id: null }, RAW);
    expect([r.id_hash, r.id_enc, r.username]).toEqual([null, null, null]);
  });
});

describe('المؤشرات', () => {
  it('p_updated_since = آخر قيمة ناقص 5 دقائق', () => {
    expect(sinceWithOverlap('2026-11-29T10:00:00.000Z')).toBe('2026-11-29T09:55:00.000Z');
    expect(sinceWithOverlap(null)).toBeNull();
  });
  it('أكبر updated_at', () => {
    expect(maxUpdatedAt([{ updated_at: '2026-11-29T01:00:00Z' }, { updated_at: '2026-11-29T03:00:00Z' }], '2026-11-29T02:00:00Z')).toBe('2026-11-29T03:00:00Z');
  });
});
