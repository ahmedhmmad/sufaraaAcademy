import { describe, expect, it } from 'vitest';
import { formatEnd, parseNotesRange } from './notes-range';

describe('parseNotesRange', () => {
  it('ينقل النطاق من الملاحظة ويُبقي بقيتها', () => {
    const r = parseNotesRange('من الفتح 24 إلى الأحقاف 5 · الحفظ ممتاز');
    expect(r?.issues).toEqual([]);
    expect(formatEnd(r!.from)).toBe('الفتح 24');
    expect(formatEnd(r!.to)).toBe('الأحقاف 5');
    expect(r?.rest).toBe('الحفظ ممتاز');
  });
  it('يتجاهل ما لا يطابق الصيغة', () => {
    expect(parseNotesRange('طالبة جديدة')).toBeNull();
    expect(parseNotesRange(null)).toBeNull();
  });
  it('يشير إلى آية ناقصة وسورة مجهولة وآية خارج السورة', () => {
    expect(parseNotesRange('من التكوير إلى النبأ 24')?.issues[0]).toContain('رقم الآية ناقص');
    expect(parseNotesRange('من الفجر 1 إلى ص16')?.issues[0]).toContain('غير معروفة');
    expect(parseNotesRange('من الناس 1 إلى العصر 9')?.issues[0]).toContain('خارج سورة');
  });
  it('يطابق الإملاء المتقارب', () => {
    expect(parseNotesRange('من الانشقاق 1 إلى الانشقاق 25')?.issues).toEqual([]);
  });
});
