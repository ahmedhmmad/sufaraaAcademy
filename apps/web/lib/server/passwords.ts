// خادم فقط (node:crypto): لا يُستورد من مكونات العميل.
import { randomInt } from 'node:crypto';

// بلا أحرف ملتبسة (0 O 1 l I)
const PASSWORD_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';

/** كلمة مرور مؤقتة عشوائية آمنة تشفيرياً، تُعرض مرة واحدة فقط. */
export function generateTempPassword(length = 12): string {
  if (length < 10) throw new Error('كلمة المرور المؤقتة قصيرة');
  let out = '';
  for (let i = 0; i < length; i++) out += PASSWORD_ALPHABET[randomInt(PASSWORD_ALPHABET.length)];
  return out;
}
