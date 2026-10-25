// أدوات اختبار التكامل الفعلي (Supabase المحلية + خادم Next.js). تُشغَّل بـ scripts/e2e.sh
import { createHmac, randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';

export const env = {
  supabaseUrl: required('E2E_SUPABASE_URL'),
  anonKey: required('E2E_ANON_KEY'),
  serviceKey: required('E2E_SERVICE_KEY'),
  webUrl: process.env.E2E_WEB_URL ?? 'http://127.0.0.1:3100',
  domain: process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local',
  podmanConnection: process.env.E2E_PODMAN_CONNECTION ?? 'sufraa',
  dbContainer: process.env.E2E_DB_CONTAINER ?? 'supabase_db_sufraa',
};

function required(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`متغير ${name} مفقود: شغّل الاختبار عبر scripts/e2e.sh`);
  return v;
}

const noPersist = { auth: { persistSession: false, autoRefreshToken: false } };

export function newClient(): SupabaseClient {
  return createClient(env.supabaseUrl, env.anonKey, noPersist);
}

export function serviceClient(): SupabaseClient {
  return createClient(env.supabaseUrl, env.serviceKey, noPersist);
}

export function emailFor(username: string): string {
  return `${username}@users.${env.domain}`;
}

export async function signIn(identifier: { email: string }, password: string) {
  const client = newClient();
  const res = await client.auth.signInWithPassword({ ...identifier, password });
  return { client, ...res };
}

export async function accessToken(client: SupabaseClient): Promise<string> {
  const { data } = await client.auth.getSession();
  if (!data.session) throw new Error('لا جلسة');
  return data.session.access_token;
}

export function jwtClaim(token: string, claim: string): unknown {
  const payload = JSON.parse(Buffer.from(token.split('.')[1]!, 'base64url').toString('utf8')) as Record<string, unknown>;
  return payload[claim];
}

export interface ApiResult {
  status: number;
  json: Record<string, unknown>;
  headers: Headers;
}

export async function api(
  path: string,
  opts: { token?: string; key?: string; body?: unknown; method?: string },
): Promise<ApiResult> {
  const headers: Record<string, string> = { 'content-type': 'application/json' };
  if (opts.token) headers.authorization = `Bearer ${opts.token}`;
  if (opts.key !== undefined) headers['idempotency-key'] = opts.key;
  const res = await fetch(`${env.webUrl}${path}`, {
    method: opts.method ?? 'POST',
    headers,
    body: opts.body === undefined ? undefined : JSON.stringify(opts.body),
  });
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  return { status: res.status, json, headers: res.headers };
}

export const newKey = () => randomUUID();

// TOTP (RFC 6238): HMAC-SHA1، 6 أرقام، خطوة 30 ثانية
function base32Decode(input: string): Buffer {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  let bits = '';
  for (const c of input.replace(/=+$/, '').toUpperCase()) {
    const v = alphabet.indexOf(c);
    if (v < 0) throw new Error('مفتاح TOTP غير صالح');
    bits += v.toString(2).padStart(5, '0');
  }
  const bytes: number[] = [];
  for (let i = 0; i + 8 <= bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8), 2));
  return Buffer.from(bytes);
}

export function totp(secret: string, at = Date.now()): string {
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(at / 1000 / 30)));
  const hmac = createHmac('sha1', base32Decode(secret)).update(counter).digest();
  const offset = hmac[hmac.length - 1]! & 0xf;
  const code = ((hmac.readUInt32BE(offset) & 0x7fffffff) % 1_000_000).toString();
  return code.padStart(6, '0');
}

/** يسجّل عامل TOTP للمستخدم المسجَّل دخوله ويرفع جلسته إلى aal2. يرجع سر TOTP. */
export async function enrollAndVerifyTotp(client: SupabaseClient): Promise<string> {
  const enrolled = await client.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'e2e' });
  if (enrolled.error || !enrolled.data) throw new Error(`فشل تسجيل MFA: ${enrolled.error?.message}`);
  const { id, totp: t } = enrolled.data;
  const verified = await client.auth.mfa.challengeAndVerify({ factorId: id, code: totp(t.secret) });
  if (verified.error) throw new Error(`فشل التحقق من MFA: ${verified.error.message}`);
  return t.secret;
}

/** استعلام SQL مباشر داخل حاوية قاعدة البيانات (للتحقق من التدقيق وحالات لا تُرى عبر الـ API). */
export function sql(query: string): string {
  return execFileSync(
    'podman',
    ['--connection', env.podmanConnection, 'exec', env.dbContainer, 'psql', '-U', 'postgres', '-d', 'postgres', '-tAc', query],
    { encoding: 'utf8' },
  ).trim();
}
