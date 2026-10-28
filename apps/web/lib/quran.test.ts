import { describe, expect, it } from 'vitest';
import { formatRange, parsePos, positionOf, posAfter, quranIndex, SURAHS, TOTAL_AYAHS } from './quran';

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
  it('نطاق قصير ربع صفحة على الأقل، ونطاق مقلوب null', async () => {
    const { suggestQuarters } = await import('./quran');
    expect(suggestQuarters(quranIndex(2, 1)!, quranIndex(2, 1)!)).toBe(1);
    expect(suggestQuarters(10, 5)).toBeNull();
  });
  it('نطاق عابر للسور يُجمع بالتتابع', async () => {
    const { suggestQuarters } = await import('./quran');
    const q = suggestQuarters(quranIndex(1, 1)!, quranIndex(2, 286)!)!;
    expect(q).toBe(4 + 192);
  });
});
