import { describe, expect, it } from 'vitest';
import { formatRange, JUZ_START, juzOf, khatmReached, nextAyahIdx, parsePos, positionOf, posAfter, posAfterInDirection, quranIndex, suggestQuarters, SURAHS, TOTAL_AYAHS } from './quran';

describe('المرجع القرآني', () => {
  it('114 سورة و6236 آية', () => {
    expect(SURAHS).toHaveLength(114);
    expect(TOTAL_AYAHS).toBe(6236);
  });
  it('الفهرس العام ذهاباً وإياباً', () => {
    expect(quranIndex(1, 1)).toBe(1);
    expect(quranIndex(2, 1)).toBe(8);
    expect(quranIndex(114, 6)).toBe(6236);
    expect(quranIndex(2, 287)).toBeNull();
    expect(quranIndex(115, 1)).toBeNull();
    for (const i of [1, 7, 8, 293, 294, 6236]) {
      const p = positionOf(i)!;
      expect(quranIndex(p.surah.number, p.ayah)).toBe(i);
    }
  });
  it('تنسيق النطاق', () => {
    expect(formatRange(quranIndex(18, 1), quranIndex(18, 15))).toBe('الكهف 1–15');
    expect(formatRange(quranIndex(1, 7), quranIndex(2, 5))).toBe('الفاتحة 7 ← البقرة 5');
    expect(formatRange(null, null)).toBeNull();
  });
  it('التحقق من النطاق', () => {
    expect(parsePos({ surah: '2', from: '1', to: '5', endSurah: '' })).toEqual({ start: 8, end: 12 });
    expect(parsePos({ surah: '1', from: '1', to: '8', endSurah: '' })).toHaveProperty('error');
    expect(parsePos({ surah: '2', from: '9', to: '5', endSurah: '' })).toHaveProperty('error');
    expect(parsePos({ surah: '1', from: '5', to: '3', endSurah: '2' })).toEqual({ start: 5, end: 10 });
    expect(parsePos({ surah: '', from: '', to: '', endSurah: '' })).toHaveProperty('error');
  });
  it('الاستكمال من آخر آية', () => {
    expect(posAfter(7)).toEqual({ surah: '2', from: '1', to: '', endSurah: '' });
    expect(posAfter(6236).surah).toBe('');
  });
});

describe('اقتراح المقدار من الآيات', () => {
  it('الفاتحة كاملة صفحة (4 أرباع) والبقرة كاملة 48 صفحة', async () => {
    const { suggestQuarters } = await import('./quran');
    expect(suggestQuarters(quranIndex(1, 1)!, quranIndex(1, 7)!)).toBe(4);
    expect(suggestQuarters(quranIndex(2, 1)!, quranIndex(2, 286)!)).toBe(192);
  });
  it('نطاق قصير ربع صفحة على الأقل، ونطاق مقلوب داخل السورة null (والعابر إلى سورة قبله صالح، D161)', async () => {
    const { suggestQuarters } = await import('./quran');
    expect(suggestQuarters(quranIndex(2, 1)!, quranIndex(2, 1)!)).toBe(1);
    expect(suggestQuarters(quranIndex(2, 10)!, quranIndex(2, 5)!)).toBeNull();
  });
  it('نطاق عابر للسور يُجمع بالتتابع', async () => {
    const { suggestQuarters } = await import('./quran');
    const q = suggestQuarters(quranIndex(1, 1)!, quranIndex(2, 286)!)!;
    expect(q).toBe(4 + 192);
  });
});

describe('الموضع التالي في اتجاه الطالب (D161، أمثلة المالك)', () => {
  const at = (s: number, a: number) => quranIndex(s, a)!;
  const pos = (idx: number | null) => (idx == null ? null : `${positionOf(idx)!.surah.name} ${positionOf(idx)!.ayah}`);
  it('«تصاعدي»: الآيات بترتيبها والسور من الناس صعوداً', () => {
    expect(pos(nextAyahIdx(at(79, 46), 'desc'))).toBe('النبأ 1');
    expect(pos(nextAyahIdx(at(78, 21), 'desc'))).toBe('النبأ 22');
    expect(pos(nextAyahIdx(at(78, 40), 'desc'))).toBe('المرسلات 1');
    expect(pos(nextAyahIdx(at(76, 25), 'desc'))).toBe('الإنسان 26');
  });
  it('«تنازلي»: البقرة 26 ← البقرة 27', () => expect(pos(nextAyahIdx(at(2, 26), 'asc'))).toBe('البقرة 27'));
  it('الختم: لا حفظ تالياً بعد آخر التسلسل، ومن بدأ من وسطه يُكمل', () => {
    const full = { quarters_in_current_juz: 80, juz_limit_quarters: 80 };
    expect(khatmReached(at(1, 7), { direction: 'desc', start_juz: 30, ...full })).toBe(true);
    expect(khatmReached(at(114, 6), { direction: 'asc', start_juz: 1, ...full })).toBe(true);
    expect(khatmReached(at(77, 50), { direction: 'asc', start_juz: 30, ...full })).toBe(true);
    // بدأ من الجزء 26 تنازلياً ووصل الناس: يُكمل من الفاتحة
    expect(khatmReached(at(114, 6), { direction: 'asc', start_juz: 26, ...full })).toBe(false);
    expect(khatmReached(at(1, 6), { direction: 'desc', start_juz: 30, ...full })).toBe(false);
    expect(khatmReached(at(1, 7), { direction: 'desc', start_juz: 30, quarters_in_current_juz: 40, juz_limit_quarters: 80 })).toBe(false);
    expect(khatmReached(null, { direction: 'desc', start_juz: 30, ...full })).toBe(false);
  });
  it('حدود الأجزاء: 29 بالملك و30 بالنبأ', () => {
    expect(pos(JUZ_START[28])).toBe('الملك 1');
    expect(pos(JUZ_START[29])).toBe('النبأ 1');
    expect(juzOf(at(114, 6))).toBe(30);
  });
  it('بلا سجل: «تصاعدي» من الجزء 30 يبدأ بالناس 1، و«تنازلي» من الجزء 1 بالفاتحة 1', () => {
    expect(posAfterInDirection(null, 'desc', 30)).toEqual({ surah: '114', from: '1', to: '', endSurah: '' });
    expect(posAfterInDirection(null, 'asc', 1)).toEqual({ surah: '1', from: '1', to: '', endSurah: '' });
  });
  it('نطاق «تصاعدي» العابر: من العاديات 11 إلى القدر 1 صالح ومقداره مقدَّر', () => {
    expect(parsePos({ surah: '100', from: '11', to: '1', endSurah: '97' })).toEqual({ start: at(100, 11), end: at(97, 1) });
    expect(suggestQuarters(at(100, 11), at(97, 1))).toBeGreaterThan(0);
    expect(parsePos({ surah: '78', from: '30', to: '10', endSurah: '' })).toEqual({ error: 'آية النهاية لا تسبق آية البداية' });
  });

  it('المقدار من صفحة كل آية في مصحف المدينة (D185): الجزء الأول 21 صفحة، والصفحة الثانية من البقرة كاملة صفحة واحدة', () => {
    expect(suggestQuarters(JUZ_START[0], JUZ_START[1] - 1)).toBe(84);
    expect(suggestQuarters(quranIndex(2, 1)!, quranIndex(2, 5)!)).toBe(4);
    expect(suggestQuarters(1, TOTAL_AYAHS)).toBe(604 * 4);
  });
});
