// تشفير رقم الهوية (D29/D82): AES-256-GCM في خادم Next.js وحده؛ المفتاح PII_ENCRYPTION_KEY (32 بايت base64)
// في /etc/sufaraa/pii.env على الخادم، ولا يدخل Postgres ولا النسخ الاحتياطية. خادم فقط (node:crypto).
// الصيغة: "v1:<iv>:<tag>:<ciphertext>" (base64url). v1 = إصدار المفتاح، لتدويره لاحقاً دون كسر القديم.
import { createCipheriv, createDecipheriv, createHmac, randomBytes } from 'node:crypto';

const VERSION = 'v1';

function key(raw = process.env.PII_ENCRYPTION_KEY): Buffer {
  if (!raw) throw new Error('PII_ENCRYPTION_KEY مفقود');
  const k = Buffer.from(raw, 'base64');
  if (k.length !== 32) throw new Error('PII_ENCRYPTION_KEY يجب أن يكون 32 بايت (base64)');
  return k;
}

/** يطبّع الرقم: يزيل المسافات والشرطات، ويقبل حروفاً لاتينية وأرقاماً (هويات وجوازات) حتى 30 خانة. */
export function normalizeNationalId(input: string): string | null {
  // علامات الاتجاه الخفية (U+200E/F، U+202A–E، U+2066–9) تأتي مع النسخ من نماذج عربية (D170)
  const v = input.replace(/[\s\-_.\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '').toUpperCase();
  if (!v) return null;
  if (!/^[0-9A-Z]{4,30}$/.test(v)) throw new Error('invalid_national_id');
  return v;
}

export function lastFour(id: string): string {
  return id.slice(-4);
}

/** بصمة الرقم المطبَّع لمنع التكرار (D148): حتمية، بمفتاح فرعي مشتق من مفتاح الهوية، فلا تُخمَّن من القاعدة وحدها. */
export function hashNationalId(id: string, rawKey?: string): string {
  const sub = createHmac('sha256', key(rawKey)).update('national-id-index:v1').digest();
  return createHmac('sha256', sub).update(id, 'utf8').digest('hex');
}

export function encryptPii(plain: string, rawKey?: string): string {
  const iv = randomBytes(12);
  const c = createCipheriv('aes-256-gcm', key(rawKey), iv);
  const ct = Buffer.concat([c.update(plain, 'utf8'), c.final()]);
  return [VERSION, iv.toString('base64url'), c.getAuthTag().toString('base64url'), ct.toString('base64url')].join(':');
}

/** يفك ويتحقق من سلامة النص (GCM): أي تعديل أو مفتاح خاطئ يرمي خطأً، لا قيمة خاطئة. */
export function decryptPii(token: string, rawKey?: string): string {
  const [ver, iv, tag, ct] = token.split(':');
  if (ver !== VERSION || !iv || !tag || ct === undefined) throw new Error('صيغة نص مشفر غير معروفة');
  const d = createDecipheriv('aes-256-gcm', key(rawKey), Buffer.from(iv, 'base64url'));
  d.setAuthTag(Buffer.from(tag, 'base64url'));
  return Buffer.concat([d.update(Buffer.from(ct, 'base64url')), d.final()]).toString('utf8');
}
