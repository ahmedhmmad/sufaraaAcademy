import data from './quran-surahs.json';

// السور وعدد آياتها (مصدر واحد مع ref.surahs في migration 20261030000002). الفهرس العام للآية: 1..6236.
export interface Surah {
  number: number;
  name: string;
  count: number;
  first: number;
}

let acc = 1;
export const SURAHS: Surah[] = (data as [string, number][]).map(([name, count], i) => {
  const s = { number: i + 1, name, count, first: acc };
  acc += count;
  return s;
});
export const TOTAL_AYAHS = acc - 1;

/** (سورة، آية) إلى الفهرس العام؛ null إن لم تكن الآية في السورة. */
export function quranIndex(surah: number, ayah: number): number | null {
  const s = SURAHS[surah - 1];
  if (!s || !Number.isInteger(ayah) || ayah < 1 || ayah > s.count) return null;
  return s.first + ayah - 1;
}

export function positionOf(idx: number): { surah: Surah; ayah: number } | null {
  if (!Number.isInteger(idx) || idx < 1 || idx > TOTAL_AYAHS) return null;
  let lo = 0;
  let hi = SURAHS.length - 1;
  while (lo < hi) {
    const mid = Math.ceil((lo + hi) / 2);
    if (SURAHS[mid]!.first <= idx) lo = mid;
    else hi = mid - 1;
  }
  const surah = SURAHS[lo]!;
  return { surah, ayah: idx - surah.first + 1 };
}

/** نطاق للعرض: «الكهف 1–15» أو «الفاتحة 7 ← البقرة 5». */
export function formatRange(start: number | null | undefined, end: number | null | undefined): string | null {
  if (start == null || end == null) return null;
  const a = positionOf(start);
  const b = positionOf(end);
  if (!a || !b) return null;
  if (a.surah.number === b.surah.number) return a.ayah === b.ayah ? `${a.surah.name} ${a.ayah}` : `${a.surah.name} ${a.ayah}–${b.ayah}`;
  return `${a.surah.name} ${a.ayah} ← ${b.surah.name} ${b.ayah}`;
}

/** الآية التالية لفهرس (لاستكمال الحفظ من حيث انتهى الطالب)؛ null بعد آخر آية. */
export function nextPosition(idx: number): { surah: number; ayah: number } | null {
  const p = positionOf(idx + 1);
  return p ? { surah: p.surah.number, ayah: p.ayah } : null;
}

export interface PosInput {
  surah: string;
  from: string;
  to: string;
  /** سورة النهاية إن امتد النطاق إلى سورة أخرى (وإلا هي سورة البداية) */
  endSurah: string;
}
export const EMPTY_POS: PosInput = { surah: '', from: '', to: '', endSurah: '' };
export const isEmptyPos = (p: PosInput) => !p.surah && !p.from.trim() && !p.to.trim();

/** من مدخلات النموذج إلى فهرسين عامين، أو رسالة خطأ بالعربية. */
export function parsePos(p: PosInput): { start: number; end: number } | { error: string } {
  const sNo = Number(p.surah);
  if (!p.surah || !SURAHS[sNo - 1]) return { error: 'اختر السورة' };
  const eNo = p.endSurah ? Number(p.endSurah) : sNo;
  if (!SURAHS[eNo - 1] || eNo < sNo) return { error: 'سورة النهاية لا تسبق سورة البداية' };
  const from = Number(p.from);
  const to = Number(p.to);
  const start = quranIndex(sNo, from);
  if (start === null) return { error: `آية البداية يجب أن تكون بين 1 و${SURAHS[sNo - 1]!.count} في سورة ${SURAHS[sNo - 1]!.name}` };
  const end = quranIndex(eNo, to);
  if (end === null) return { error: `آية النهاية يجب أن تكون بين 1 و${SURAHS[eNo - 1]!.count} في سورة ${SURAHS[eNo - 1]!.name}` };
  if (end < start) return { error: 'آية النهاية لا تسبق آية البداية' };
  return { start, end };
}

/** مدخلات مبدئية تبدأ من الآية التي تلي نهاية آخر حفظ. */
export function posAfter(lastEnd: number | null): PosInput {
  if (lastEnd == null) return EMPTY_POS;
  const n = nextPosition(lastEnd);
  return n ? { surah: String(n.surah), from: String(n.ayah), to: '', endSurah: '' } : EMPTY_POS;
}
