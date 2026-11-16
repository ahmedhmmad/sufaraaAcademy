// استخراج نطاق الحفظ الجديد المكتوب في «ملاحظات المعلم» ونقله إلى عمودَي «من السورة» و«إلى السورة» (D104).
// الصيغة المقروءة: «من الفتح 24 إلى الأحقاف 5 · بقية الملاحظة». ما لا يطابق الصيغة يبقى ملاحظة كما هو،
// وما طابقها بخطأ (سورة غير معروفة، آية ناقصة أو خارج السورة) يُعاد في issues ليصححه المعلم.
import { SURAHS } from '@/lib/quran';

export interface RangeEnd {
  surah: string;
  ayah: number | null;
}

export interface NotesRange {
  from: RangeEnd;
  to: RangeEnd;
  /** النص المتبقي من الملاحظة بعد نقل النطاق */
  rest: string;
  /** أخطاء النطاق ليصححها المعلم */
  issues: string[];
}

/** توحيد الإملاء للمطابقة: بلا تشكيل ولا «سورة»، والهمزات والياء والتاء المربوطة. */
function norm(s: string): string {
  return s
    .replace(/[ً-ٰٟـ]/g, '')
    .replace(/^سورة\s+/, '')
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/\s+/g, ' ')
    .trim();
}

const BY_NAME = new Map(SURAHS.map((s) => [norm(s.name), s]));
// أسماء شائعة بإملاء مختلف
for (const [alias, canonical] of [['الانشقاق', 'الإنشقاق'], ['الاحقاف', 'الأحقاف']] as const) {
  const s = BY_NAME.get(norm(canonical));
  if (s) BY_NAME.set(norm(alias), s);
}

function end(text: string): { end: RangeEnd; issue: string | null } {
  const m = text.trim().match(/^(.*?)(?:\s+(\d{1,3}))?$/);
  const name = (m?.[1] ?? '').trim();
  const ayah = m?.[2] ? Number(m[2]) : null;
  const s = BY_NAME.get(norm(name));
  if (!s) return { end: { surah: name, ayah }, issue: `سورة غير معروفة: «${name}»` };
  if (ayah === null) return { end: { surah: s.name, ayah: null }, issue: `رقم الآية ناقص بعد «${s.name}»` };
  if (ayah < 1 || ayah > s.count) return { end: { surah: s.name, ayah }, issue: `الآية ${ayah} خارج سورة ${s.name} (آياتها ${s.count})` };
  return { end: { surah: s.name, ayah }, issue: null };
}

export function parseNotesRange(notes: string | null | undefined): NotesRange | null {
  const text = (notes ?? '').replace(/\s+/g, ' ').trim();
  const m = text.match(/^من\s+(.+?)\s+إلى\s+([^·]+?)\s*(?:·\s*(.*))?$/);
  if (!m) return null;
  const a = end(m[1]!);
  const b = end(m[2]!);
  return { from: a.end, to: b.end, rest: (m[3] ?? '').trim(), issues: [a.issue, b.issue].filter((x): x is string => !!x) };
}

export function formatEnd(e: RangeEnd): string {
  return e.ayah === null ? e.surah : `${e.surah} ${e.ayah}`;
}
