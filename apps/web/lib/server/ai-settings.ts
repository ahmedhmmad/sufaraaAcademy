// مفتاح OpenRouter (D225): يُشفَّر هنا بمفتاح فرعي مشتق من PII_ENCRYPTION_KEY (الذي لا يدخل Postgres ولا النسخ الاحتياطية)،
// فلا يلزم سرّ جديد على الخادم، ولا يصلح المشفَّر لرقم الهوية ولا العكس. خادم فقط (node:crypto).
import { createHmac } from 'node:crypto';
import { decryptPii, encryptPii } from './pii';

function aiKey(raw = process.env.PII_ENCRYPTION_KEY): string {
  if (!raw) throw new Error('PII_ENCRYPTION_KEY مفقود');
  const k = Buffer.from(raw, 'base64');
  if (k.length !== 32) throw new Error('PII_ENCRYPTION_KEY يجب أن يكون 32 بايت (base64)');
  return createHmac('sha256', k).update('ai-settings-key:v1').digest().toString('base64');
}

/** يطبّع المفتاح المُلصق: بلا مسافات أو علامات اتجاه خفية؛ ويرفض ما ليس محارف ASCII مرئية (20–300). */
export function normalizeApiKey(input: string): string | null {
  const v = input.replace(/[\s‎‏‪-‮⁦-⁩]/g, '');
  return /^[\x21-\x7e]{20,300}$/.test(v) ? v : null;
}

export function encryptAiKey(plain: string, rawKey?: string): { token: string; last4: string } {
  return { token: encryptPii(plain, aiKey(rawKey)), last4: plain.slice(-4) };
}

export function decryptAiKey(token: string, rawKey?: string): string {
  return decryptPii(token, aiKey(rawKey));
}
