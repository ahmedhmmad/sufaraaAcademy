// أرقام الجوال والواتساب كما يكتبها الناس (طلب المالك 2026-11-18): تُحوَّل إلى الصيغة الدولية التي تحفظها القاعدة (+970…).
// 0599… أو 056… ← فلسطين (+970)، و01xxxxxxxxx (11 رقماً) ← مصر (+20)، و00… ← +…، و970/972/20… بلا + ← +…
// والفارغ ← null. والرقم غير المفهوم ← خطأ واضح بدل «البيانات غير صالحة».

const AR = '٠١٢٣٤٥٦٧٨٩';
const E164 = /^\+[1-9]\d{6,14}$/;

export type PhoneResult = { ok: true; value: string | null } | { ok: false };

export function normalizePhone(raw: string | null | undefined): PhoneResult {
  let s = (raw ?? '').replace(/[٠-٩]/g, (d) => String(AR.indexOf(d))).replace(/[\s\-().]/g, '');
  if (!s) return { ok: true, value: null };
  if (s.startsWith('00')) s = `+${s.slice(2)}`;
  else if (/^05\d{8}$/.test(s)) s = `+970${s.slice(1)}`;
  else if (/^01\d{9}$/.test(s)) s = `+20${s.slice(1)}`;
  else if (/^(970|972|20)\d{8,10}$/.test(s)) s = `+${s}`;
  return E164.test(s) ? { ok: true, value: s } : { ok: false };
}

export const PHONE_HINT = 'اكتبه مثل 0599123456 أو 00970599123456';
