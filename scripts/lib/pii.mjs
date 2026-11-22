// نسخة سكربتات Node من apps/web/lib/server/pii.ts (الصيغة نفسها: v1:<iv>:<tag>:<ct> بـ AES-256-GCM).
// اختبار apps/web/lib/server/pii-mjs.test.ts يتحقق أن كلاً منهما يفك ما يشفّره الآخر.
import { createCipheriv, createDecipheriv, createHmac, randomBytes } from 'node:crypto';

function key(raw = process.env.PII_ENCRYPTION_KEY) {
  if (!raw) throw new Error('PII_ENCRYPTION_KEY مفقود');
  const k = Buffer.from(raw, 'base64');
  if (k.length !== 32) throw new Error('PII_ENCRYPTION_KEY يجب أن يكون 32 بايت (base64)');
  return k;
}
export function normalizeNationalId(input) {
  const v = String(input).replace(/[\s\-_.]/g, '').toUpperCase();
  if (!v) return null;
  if (!/^[0-9A-Z]{4,30}$/.test(v)) throw new Error('invalid_national_id');
  return v;
}
export const lastFour = (id) => id.slice(-4);
export function hashNationalId(id, rawKey) {
  const sub = createHmac('sha256', key(rawKey)).update('national-id-index:v1').digest();
  return createHmac('sha256', sub).update(id, 'utf8').digest('hex');
}
export function encryptPii(plain, rawKey) {
  const iv = randomBytes(12);
  const c = createCipheriv('aes-256-gcm', key(rawKey), iv);
  const ct = Buffer.concat([c.update(plain, 'utf8'), c.final()]);
  return ['v1', iv.toString('base64url'), c.getAuthTag().toString('base64url'), ct.toString('base64url')].join(':');
}
export function decryptPii(token, rawKey) {
  const [ver, iv, tag, ct] = token.split(':');
  if (ver !== 'v1' || !iv || !tag || ct === undefined) throw new Error('صيغة نص مشفر غير معروفة');
  const d = createDecipheriv('aes-256-gcm', key(rawKey), Buffer.from(iv, 'base64url'));
  d.setAuthTag(Buffer.from(tag, 'base64url'));
  return Buffer.concat([d.update(Buffer.from(ct, 'base64url')), d.final()]).toString('utf8');
}
/** قيمة bytea لـ PostgREST */
export const toByteaHex = (token) => `\\x${Buffer.from(token, 'utf8').toString('hex')}`;
