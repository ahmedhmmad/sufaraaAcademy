import { describe, expect, it } from 'vitest';
import { derivedMemorizedJuz, formatEnd, parseNotesRange } from './notes-range';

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
    expect(parseNotesRange('من الفجر 1 إلى سورة وهمية 3')?.issues[0]).toContain('غير معروفة');
    expect(parseNotesRange('من الناس 1 إلى العصر 9')?.issues[0]).toContain('خارج سورة');
  });
  it('يطابق الإملاء المتقارب', () => {
    expect(parseNotesRange('من الانشقاق 1 إلى الانشقاق 25')?.issues).toEqual([]);
  });
});

describe('ملاحظات التقارير القديمة المنظَّمة', () => {
  it('تنقل الحفظ بالكامل والحضور والغياب إلى أعمدتها', () => {
    const r = parseNotesRange('من الزخرف 18 إلى الدخان 18 · الحفظ بالكامل: 5 · أيام الحضور: 11');
    expect(r).toMatchObject({ memorized: 5, attendance: 11, rest: '', issues: [] });
    const w = parseNotesRange('من البقرة 1 إلى البقرة 141 · الحفظ بالكامل: 1 · أيام الحضور: 15 · طالبة جديدة');
    expect(w).toMatchObject({ memorized: 1, attendance: 15, rest: 'طالبة جديدة' });
    expect(parseNotesRange('من التحريم إلى الممتحنة · الحفظ بالكامل: 3 أجزاء · أيام الحضور: 17 · التغيب بسبب الظروف')?.memorized).toBe(3);
  });
  it('الغياب وصفحات كتاب القراءة', () => {
    expect(parseNotesRange('من الناس إلى الشمس · الحفظ بالكامل: 0 · أيام الغياب: 2')).toMatchObject({ memorized: 0, absence: 2 });
    const r = parseNotesRange('من صفحة 4 إلى صفحة 21 (كتاب القراءة) · الصفحات: 17 · أيام الحضور: 11');
    expect(r).toMatchObject({ readingPages: { from: 4, to: 21 }, pages: 17, attendance: 11, issues: [] });
  });
  it('يتجاهل «من * إلى *»', () => {
    const r = parseNotesRange('من * إلى * · الحفظ بالكامل: 7 · أيام الحضور: 12 · الصفحات (كما في التقرير): . · اختبار 7 مجتمع');
    expect(r).toMatchObject({ memorized: 7, attendance: 12, rest: 'اختبار 7 مجتمع', issues: [] });
  });
  it('الحفظ العكسي (من عمّ إلى الأول) يحسب الأجزاء من جهة الوصول', () => {
    const asc = parseNotesRange('من الأحقاف 1 إلى الحديد 5');
    const desc = parseNotesRange('من الناس 1 إلى الجن 5');
    expect(desc?.descending).toBe(true);
    expect(derivedMemorizedJuz(desc!)).toBeGreaterThan(0);
    expect(derivedMemorizedJuz(desc!)).toBeLessThanOrEqual(2); // وصل إلى الجزء 29: أتمّ الجزء 30
    expect(asc?.descending).toBe(false);
  });
});
