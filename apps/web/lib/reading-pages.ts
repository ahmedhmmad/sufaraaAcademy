import { latinDigits } from './identity';

/** صفحة البداية المقترحة: التالية لآخر صفحة سُجّلت، و1 لمن لم يبدأ؛ فارغة إن أتمّ الكتاب (D106). */
export function suggestedFromPage(last: number, max: number): string {
  return last < max ? String(Math.max(0, last) + 1) : '';
}

const toInt = (raw: string): number | null => {
  const s = latinDigits(raw).replace(/[\s\u200e\u200f\u061c]/g, '');
  return /^\d+$/.test(s) ? Number(s) : null;
};

/**
 * نطاق صفحات القراءة العربية من خانتي «من صفحة» و«إلى صفحة».
 * البداية الفارغة تأخذ المقترحة، والنهاية الفارغة تساوي البداية، والأرقام العربية مقبولة.
 */
export function parseReadingRange(from: string, to: string, last: number, max: number):
  { ok: true; start: number; end: number } | { ok: false; error: string } {
  const fromRaw = from.trim() || suggestedFromPage(last, max);
  if (!fromRaw) return { ok: false, error: 'اكتب صفحة البداية' };
  const start = toInt(fromRaw);
  if (start === null) return { ok: false, error: 'صفحة البداية رقم صحيح' };
  const end = to.trim() ? toInt(to) : start;
  if (end === null) return { ok: false, error: 'صفحة النهاية رقم صحيح' };
  if (start < 1 || start > max) return { ok: false, error: `صفحة البداية من 1 إلى ${max}` };
  if (end > max) return { ok: false, error: `آخر صفحة في الكتاب ${max}` };
  if (end < start) return { ok: false, error: 'صفحة النهاية لا تسبق صفحة البداية' };
  return { ok: true, start, end };
}
