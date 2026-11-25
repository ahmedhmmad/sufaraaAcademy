// معرّفات الدخول (docs/spec/11-authentication.md)
export const USERNAME_RE = /^[a-z0-9._]{4,30}$/;
export const E164_RE = /^\+[1-9][0-9]{6,14}$/;

/** البادئة المحجوزة للبريد الاصطناعي المشتق من الجوال: لا يُسمح بها في أسماء المستخدمين. */
export const PHONE_LOGIN_PREFIX = 'tel.';

/** الأرقام العربية والفارسية (٠١٢ ۰۱۲) إلى لاتينية: من يكتب رقم هويته بلوحة عربية (D170). */
export function latinDigits(input: string): string {
  return input.replace(/[٠-٩۰-۹]/g, (d) => String(d.charCodeAt(0) & 0xf));
}

export function normalizeUsername(input: string): string {
  return latinDigits(input).trim().toLowerCase();
}

export function isValidUsername(username: string): boolean {
  return USERNAME_RE.test(username) && !username.startsWith(PHONE_LOGIN_PREFIX);
}

/**
 * البريد الاصطناعي لأسماء المستخدمين (طلاب وطاقم بلا بريد حقيقي).
 * نطاق فرعي واحد للجميع حتى يحوّل العميل الاسم إلى بريد دون معرفة نوع الحساب.
 * بلا سجل MX، ولا يُرسل النظام أي بريد (D31).
 */
export function usernameToLoginEmail(username: string, academyDomain: string): string {
  return `${normalizeUsername(username)}@users.${academyDomain}`;
}

/**
 * ولي الأمر يدخل بجوّاله، لكنه يُخزَّن في Auth ببريد اصطناعي مشتق منه.
 * السبب: Supabase تعطّل دخول الهاتف إن لم يُضبط مزوّد SMS، والنظام لا يعتمد على جهة خارجية (D31).
 * الجوال الحقيقي يبقى في profiles.phone. (OTP عبر SMS لاحقاً، D19، يضيف الجوال لحساب Auth حينها.)
 */
export function phoneToLoginEmail(phone: string, academyDomain: string): string {
  return `${PHONE_LOGIN_PREFIX}${phone.replace(/\D/g, '')}@users.${academyDomain}`;
}

export interface LoginCredentials {
  email: string;
}

/** يحدد كيف يدخل المستخدم: بريد حقيقي، أو جوال E.164، أو اسم مستخدم. كلها تنتهي ببريد دخول. */
export function resolveLoginIdentifier(input: string, academyDomain: string): LoginCredentials | null {
  const value = latinDigits(input).trim();
  if (!value) return null;
  if (value.includes('@')) return { email: value.toLowerCase() };
  if (E164_RE.test(value)) return { email: phoneToLoginEmail(value, academyDomain) };
  const username = normalizeUsername(value);
  if (isValidUsername(username)) return { email: usernameToLoginEmail(username, academyDomain) };
  return null;
}

/** اسم المستخدم من رقم الهوية (D170): أرقام لاتينية بلا مسافات ولا شرطات، أحرف صغيرة؛ null إن لم يصلح اسماً. */
export function nationalIdToUsername(input: string): string | null {
  const v = latinDigits(input).replace(/[\s\-_.\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '').toLowerCase();
  return v && isValidUsername(v) ? v : null;
}

/**
 * يملأ حقل اسم المستخدم في النموذج نفسه من رقم الهوية أثناء الكتابة (D170)، ما دام الحقل فارغاً أو بقيمة ملأها هو؛
 * فإن كتب المستخدم اسماً بنفسه لا يُستبدل. للنماذج غير المتحكَّم بها (FormData).
 */
export function fillUsernameFromId(idInput: HTMLInputElement, fieldName = 'username'): void {
  const target = idInput.form?.elements.namedItem(fieldName);
  if (!(target instanceof HTMLInputElement)) return;
  if (target.value !== '' && target.value !== (target.dataset.fromId ?? '')) return;
  const next = nationalIdToUsername(idInput.value) ?? '';
  target.value = next;
  target.dataset.fromId = next;
}
