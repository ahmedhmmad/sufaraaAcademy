// خادم فقط (node:crypto): لا يُستورد من مكونات العميل.
import { randomInt } from 'node:crypto';

// بلا أحرف ملتبسة (0 O 1 l I)
const PASSWORD_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';

/**
 * كلمة المرور الافتراضية الموحَّدة (D170، spec/69) من متغير الخادم DEFAULT_TEMP_PASSWORD
 * (/etc/sufaraa/default-password.env عبر deploy/install-default-password.sh). null إن لم تُضبط أو كانت أقصر من 8.
 */
export function defaultTempPassword(raw = process.env.DEFAULT_TEMP_PASSWORD): string | null {
  const v = raw?.trim();
  return v && v.length >= 8 ? v : null;
}

/** كلمة البداية لحساب جديد أو معاد تعيينه: الافتراضية الموحَّدة، إلا لمن له دور عام (D170: الإدارة مستثناة) أو إن لم تُضبط. */
export function startingPassword(hasGlobalRole: boolean): string {
  return (!hasGlobalRole && defaultTempPassword()) || generateTempPassword();
}

/** كلمة مرور مؤقتة عشوائية آمنة تشفيرياً، تُعرض مرة واحدة فقط. */
export function generateTempPassword(length = 12): string {
  if (length < 10) throw new Error('كلمة المرور المؤقتة قصيرة');
  let out = '';
  for (let i = 0; i < length; i++) out += PASSWORD_ALPHABET[randomInt(PASSWORD_ALPHABET.length)];
  return out;
}
