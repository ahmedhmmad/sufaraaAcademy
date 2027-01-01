import pageData from './quran-pages.json';
import data from './quran-surahs.json';

// السور وعدد آياتها (مصدر واحد مع ref.surahs في migration 20261030000002). الفهرس العام للآية: 1..6236.
export interface Surah {
  number: number;
  name: string;
  count: number;
  first: number;
  /** صفحة البداية والنهاية في مصحف المدينة (مصدر: mp3quran.net/api/v3/suwar) */
  startPage: number;
  endPage: number;
}

let acc = 1;
export const SURAHS: Surah[] = (data as [string, number, number, number][]).map(([name, count, startPage, endPage], i) => {
  const s = { number: i + 1, name, count, first: acc, startPage, endPage };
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


/** صفحة كل آية في مصحف المدينة (604 صفحات) من ref.quran_ayahs (D174، AlQuran Cloud)، وعدد آيات كل صفحة */
const PAGE_OF = pageData as number[];
const AYAHS_ON_PAGE: number[] = new Array(605).fill(0);
for (const p of PAGE_OF) AYAHS_ON_PAGE[p]!++;

/** صفحات نطاق آيات [from, to]: لكل صفحة حصة آيات النطاق منها (كحساب الإنجاز في الخادم، D174) */
export function pagesOfRange(from: number, to: number): number {
  let pages = 0;
  for (let i = from; i <= to; i++) pages += 1 / AYAHS_ON_PAGE[PAGE_OF[i - 1]!]!;
  return pages;
}

/** مقدار نطاق الآيات بالأرباع من صفحة كل آية في مصحف المدينة (D185: بيانات دقيقة، لا تقدير بالسورة) */
export function suggestQuarters(start: number, end: number): number | null {
  const a = positionOf(start);
  const b = positionOf(end);
  if (!a || !b) return null;
  let pages: number;
  if (end >= start) pages = pagesOfRange(start, end);
  else {
    // «تصاعدي» العابر إلى سورة قبله (D161): باقي سورة البداية، والسور بينهما كاملة، وأول سورة النهاية
    if (a.surah.number === b.surah.number) return null;
    pages = pagesOfRange(start, a.surah.first + a.surah.count - 1) + pagesOfRange(b.surah.first + b.surah.count, a.surah.first - 1) + pagesOfRange(b.surah.first, end);
  }
  return Math.max(1, Math.round(pages * 4));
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

/** بداية الأجزاء الثلاثين بالفهرس العام (مصحف المدينة برواية حفص)؛ مطابق لـ private.juz_start في migration 20261123000801 */
export const JUZ_START = [1, 149, 260, 386, 517, 641, 751, 900, 1042, 1201, 1328, 1479, 1649, 1803, 2030, 2215, 2484, 2674, 2876, 3215, 3386, 3564, 3733, 4090, 4265, 4511, 4706, 5105, 5242, 5673] as const;
export const juzEnd = (juz: number) => (juz === 30 ? TOTAL_AYAHS : JUZ_START[juz]! - 1);
export function juzOf(idx: number): number {
  let j = 1;
  for (let k = 1; k <= 30; k++) if (JUZ_START[k - 1]! <= idx) j = k;
  return j;
}

/**
 * الآية التالية في اتجاه حفظ الطالب (D161، مطابق لـ private.next_ayah_idx): الآيات داخل السورة بترتيبها دائماً،
 * وبعد آخر السورة: «تنازلي» (asc، من الفاتحة) أول السورة التالية، و«تصاعدي» (desc، من الناس) أول السورة التي قبلها
 * (النازعات 46 ← النبأ 1، والنبأ 40 ← المرسلات 1).
 */
export function nextAyahIdx(end: number, direction: string | null | undefined): number | null {
  const p = positionOf(end);
  if (!p) return null;
  if (p.ayah < p.surah.count) return end + 1;
  if (direction === 'desc') return SURAHS[(p.surah.number === 1 ? 114 : p.surah.number - 1) - 1]!.first;
  return end === TOTAL_AYAHS ? 1 : end + 1;
}

/** أول الجزء لمن لا سجل له: من الفاتحة أوله، ومن الناس أول آخر سورة فيه (مطابق لـ private.juz_entry_idx) */
export function juzEntryIdx(juz: number, direction: string | null | undefined): number {
  const start = JUZ_START[juz - 1]!;
  if (direction !== 'desc') return start;
  return Math.max(start, positionOf(juzEnd(juz))!.surah.first);
}

/**
 * هل بلغ الطالب آخر تسلسله (الختم) فلا حفظ تالياً؟ الآية التالية تعود إلى بداية تسلسله، وجزؤه الأخير مكتمل.
 * من بدأ من وسط المصحف ووصل الناس أو الفاتحة يُكمل من الطرف الآخر (D78)، فلا يُعدّ خاتماً.
 */
export function khatmReached(
  lastEnd: number | null,
  p: { direction?: string | null; start_juz?: number | null; quarters_in_current_juz: number; juz_limit_quarters: number } | null | undefined,
): boolean {
  if (lastEnd == null || !p) return false;
  const start = p.start_juz ?? (p.direction === 'desc' ? 30 : 1);
  return p.quarters_in_current_juz >= p.juz_limit_quarters && nextAyahIdx(lastEnd, p.direction) === juzEntryIdx(start, p.direction);
}

/** موضع البداية بعد آخر آية في اتجاه الطالب، أو أول جزء البداية إن لم يكن له سجل */
export function posAfterInDirection(lastEnd: number | null, direction: string | null | undefined, startJuz?: number | null): PosInput {
  const idx = lastEnd != null ? nextAyahIdx(lastEnd, direction) : startJuz && startJuz >= 1 && startJuz <= 30 ? juzEntryIdx(startJuz, direction) : null;
  const p = idx != null ? positionOf(idx) : null;
  return p ? { surah: String(p.surah.number), from: String(p.ayah), to: '', endSurah: '' } : EMPTY_POS;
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
  if (!SURAHS[eNo - 1]) return { error: 'اختر سورة النهاية' };
  const from = Number(p.from);
  const to = Number(p.to);
  const start = quranIndex(sNo, from);
  if (start === null) return { error: `آية البداية يجب أن تكون بين 1 و${SURAHS[sNo - 1]!.count} في سورة ${SURAHS[sNo - 1]!.name}` };
  const end = quranIndex(eNo, to);
  if (end === null) return { error: `آية النهاية يجب أن تكون بين 1 و${SURAHS[eNo - 1]!.count} في سورة ${SURAHS[eNo - 1]!.name}` };
  // داخل السورة بترتيبها؛ والعبور إلى سورة قبلها «تصاعدي» (D161)
  if (eNo === sNo && end < start) return { error: 'آية النهاية لا تسبق آية البداية' };
  return { start, end };
}

/** مدخلات مبدئية تبدأ من الآية التي تلي نهاية آخر حفظ. */
export function posAfter(lastEnd: number | null): PosInput {
  if (lastEnd == null) return EMPTY_POS;
  const n = nextPosition(lastEnd);
  return n ? { surah: String(n.surah), from: String(n.ayah), to: '', endSurah: '' } : EMPTY_POS;
}
