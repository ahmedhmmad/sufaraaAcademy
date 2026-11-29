import { describe, expect, it } from 'vitest';
import { quranIndex } from './quran';
import { findOverlap, overlapWarning, rangesOverlap, rangeSpans } from './work-overlap';

const i = (s: number, a: number) => quranIndex(s, a)!;

describe('تداخل نطاق العمل مع السابق', () => {
  it('البقرة 1–25 بعد البقرة 1–20 متداخل، وبعد 21–30 غير متداخل مع 1–20', () => {
    expect(rangesOverlap(i(2, 1), i(2, 25), i(2, 1), i(2, 20))).toBe(true);
    expect(rangesOverlap(i(2, 21), i(2, 30), i(2, 1), i(2, 20))).toBe(false);
    expect(rangesOverlap(i(2, 20), i(2, 30), i(2, 1), i(2, 20))).toBe(true); // آية مشتركة واحدة
  });

  it('العابر إلى سورة قبله (D161): النازعات 40 ← النبأ 5 يغطي آخر النازعات وأول النبأ فقط', () => {
    const [s, e] = [i(79, 40), i(78, 5)];
    expect(rangeSpans(s, e)).toEqual([[i(79, 40), i(79, 46)], [i(78, 1), i(78, 5)]]);
    expect(rangesOverlap(s, e, i(78, 3), i(78, 10))).toBe(true);
    expect(rangesOverlap(s, e, i(78, 6), i(78, 40))).toBe(false);
    expect(rangesOverlap(s, e, i(79, 1), i(79, 39))).toBe(false);
  });

  it('العابر فوق سور كاملة يغطيها: عبس 1 ← النبأ 1 يشمل النازعات', () => {
    expect(rangesOverlap(i(80, 1), i(78, 1), i(79, 10), i(79, 12))).toBe(true);
  });

  it('أحدث عمل من النوع نفسه فقط، وبلا موضع لا يُقارن', () => {
    const past = [
      { kind: 'review', start: i(2, 1), end: i(2, 20), date: '2026-11-29' },
      { kind: 'new_memorization', start: null, end: null, date: '2026-11-28' },
      { kind: 'new_memorization', start: i(2, 1), end: i(2, 20), date: '2026-11-27' },
      { kind: 'new_memorization', start: i(2, 5), end: i(2, 8), date: '2026-11-20' },
    ];
    expect(findOverlap('new_memorization', i(2, 1), i(2, 25), past)?.date).toBe('2026-11-27');
    expect(findOverlap('tathbeet', i(2, 1), i(2, 25), past)).toBeNull();
    expect(findOverlap('new_memorization', i(2, 30), i(2, 40), past)).toBeNull();
  });

  it('نص التنبيه يذكر النطاقين واليوم', () => {
    const hit = { kind: 'new_memorization', start: i(2, 1), end: i(2, 20), date: '2026-11-27' };
    expect(overlapWarning('الحفظ الجديد', i(2, 1), i(2, 25), hit)).toBe('الحفظ الجديد: البقرة 1–25 يتداخل مع ما سُجّل له يوم 2026-11-27 (البقرة 1–20). هل تحفظه مع ذلك؟');
  });
});
