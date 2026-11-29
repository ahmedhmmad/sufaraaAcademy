import { describe, expect, it } from 'vitest';
import { parseReadingRange, suggestedFromPage } from './reading-pages';

describe('نطاق صفحات القراءة العربية', () => {
  it('الطالب الجديد تُقترح له الصفحة 1', () => expect(suggestedFromPage(0, 42)).toBe('1'));
  it('بعد آخر صفحة سُجّلت', () => expect(suggestedFromPage(7, 42)).toBe('8'));
  it('أتمّ الكتاب: لا اقتراح', () => expect(suggestedFromPage(42, 42)).toBe(''));
  it('البداية الفارغة تأخذ المقترحة (الرقم الظاهر للمعلم)', () =>
    expect(parseReadingRange('', '10', 0, 42)).toEqual({ ok: true, start: 1, end: 10 }));
  it('النهاية الفارغة تساوي البداية', () => expect(parseReadingRange('5', '', 0, 42)).toEqual({ ok: true, start: 5, end: 5 }));
  it('أرقام عربية وعلامات اتجاه', () =>
    expect(parseReadingRange('١', '\u200f١٠ ', 0, 42)).toEqual({ ok: true, start: 1, end: 10 }));
  it('رسائل محددة', () => {
    expect(parseReadingRange('', '', 42, 42)).toEqual({ ok: false, error: 'اكتب صفحة البداية' });
    expect(parseReadingRange('1', '50', 0, 42)).toEqual({ ok: false, error: 'آخر صفحة في الكتاب 42' });
    expect(parseReadingRange('10', '3', 0, 42)).toEqual({ ok: false, error: 'صفحة النهاية لا تسبق صفحة البداية' });
    expect(parseReadingRange('0', '3', 0, 42)).toEqual({ ok: false, error: 'صفحة البداية من 1 إلى 42' });
    expect(parseReadingRange('1.5', '3', 0, 42)).toEqual({ ok: false, error: 'صفحة البداية رقم صحيح' });
  });
});
