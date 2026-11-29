// تداخل نطاق جديد مع عمل سابق من النوع نفسه (حفظ أو مراجعة أو تثبيت): يُنبَّه المعلم ويؤكد قبل الحفظ.
// مطابق لـ apps/mobile/lib/core/work_overlap.dart.
import { formatRange, positionOf } from './quran';

export interface PastRange {
  kind: string;
  start: number | null;
  end: number | null;
  date: string;
}

/** الآيات التي يغطيها نطاق بالفهرس العام؛ والعابر إلى سورة قبله (D161) باقي سورة البداية والسور بينهما وأول سورة النهاية. */
export function rangeSpans(start: number, end: number): [number, number][] {
  if (end >= start) return [[start, end]];
  const a = positionOf(start);
  const b = positionOf(end);
  if (!a || !b) return [];
  const spans: [number, number][] = [[start, a.surah.first + a.surah.count - 1], [b.surah.first, end]];
  const midFrom = b.surah.first + b.surah.count;
  const midTo = a.surah.first - 1;
  if (midFrom <= midTo) spans.push([midFrom, midTo]);
  return spans;
}

export function rangesOverlap(s1: number, e1: number, s2: number, e2: number): boolean {
  const b = rangeSpans(s2, e2);
  return rangeSpans(s1, e1).some(([x1, y1]) => b.some(([x2, y2]) => x1 <= y2 && x2 <= y1));
}

/** أحدث عمل سابق من النوع نفسه يتداخل نطاقه مع النطاق الجديد ([past] الأحدث أولاً). */
export function findOverlap(kind: string, start: number, end: number, past: PastRange[]): PastRange | null {
  return past.find((p) => p.kind === kind && p.start != null && p.end != null && rangesOverlap(start, end, p.start, p.end)) ?? null;
}

export function overlapWarning(label: string, start: number, end: number, hit: PastRange): string {
  return `${label}: ${formatRange(start, end)} يتداخل مع ما سُجّل له يوم ${hit.date} (${formatRange(hit.start, hit.end)}). هل تحفظه مع ذلك؟`;
}
