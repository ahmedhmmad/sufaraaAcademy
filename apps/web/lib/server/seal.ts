// ختم الشهادات (D14، BR-6.3، D91): Ed25519 على حمولة قانونية. المفتاح الخاص في أسرار الخادم (CERT_SEAL_KEY، PKCS8 base64)
// ولا يدخل القاعدة؛ والعامة بمعرّفاتها (CERT_SEAL_PUBLIC_KEYS، JSON {key_id: spki base64}) فيبقى القديم صالحاً عند التدوير (AC-8.5).
import { createHash, createPrivateKey, createPublicKey, sign, verify } from 'node:crypto';

export interface SealPayload {
  serial: string;
  student_display_name: string;
  kind: string;
  related: string | null;
  issued_at: string;
  center_code: string;
  pdf_sha256: string;
  key_id: string;
}

/** JSON بمفاتيح مرتبة (القانونية): نفس الحمولة تعطي نفس النص دائماً */
export function canonicalJson(v: unknown): string {
  if (v === null || typeof v !== 'object') return JSON.stringify(v);
  if (Array.isArray(v)) return `[${v.map(canonicalJson).join(',')}]`;
  const o = v as Record<string, unknown>;
  return `{${Object.keys(o)
    .sort()
    .filter((k) => o[k] !== undefined)
    .map((k) => `${JSON.stringify(k)}:${canonicalJson(o[k])}`)
    .join(',')}}`;
}

export const sha256Hex = (b: Uint8Array) => createHash('sha256').update(b).digest('hex');

function privateKey() {
  const raw = process.env.CERT_SEAL_KEY;
  if (!raw) throw new Error('CERT_SEAL_KEY غير مضبوط');
  return createPrivateKey({ key: Buffer.from(raw, 'base64'), format: 'der', type: 'pkcs8' });
}

export function currentKeyId(): string {
  return process.env.CERT_SEAL_KEY_ID || 'k1';
}

export function sealPayload(p: SealPayload): string {
  return sign(null, Buffer.from(canonicalJson(p)), privateKey()).toString('base64url');
}

/** المفاتيح العامة: المنشورة بمعرّفاتها، والحالي مشتقاً من الخاص */
export function publicKeys(): Record<string, string> {
  const keys: Record<string, string> = {};
  try {
    Object.assign(keys, JSON.parse(process.env.CERT_SEAL_PUBLIC_KEYS || '{}'));
  } catch {
    /* تجاهل قيمة تالفة */
  }
  if (process.env.CERT_SEAL_KEY && !keys[currentKeyId()]) {
    keys[currentKeyId()] = createPublicKey(privateKey()).export({ format: 'der', type: 'spki' }).toString('base64');
  }
  return keys;
}

export function verifySeal(p: SealPayload, seal: string): boolean {
  const spki = publicKeys()[p.key_id];
  if (!spki) return false;
  try {
    const key = createPublicKey({ key: Buffer.from(spki, 'base64'), format: 'der', type: 'spki' });
    return verify(null, Buffer.from(canonicalJson(p)), key, Buffer.from(seal, 'base64url'));
  } catch {
    return false;
  }
}
