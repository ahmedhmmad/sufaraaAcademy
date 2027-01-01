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
  it('نطاق في جزء عمّ لا يُعرف اتجاهه لا يُحسب 29 جزءاً', () => {
    expect(derivedMemorizedJuz(parseNotesRange('من النبأ 1 إلى النبأ 20')!)).toBeNull();
    expect(derivedMemorizedJuz(parseNotesRange('آخر ما وصل إليه: الفيل 5')!)).toBeNull();
    expect(derivedMemorizedJuz(parseNotesRange('من الناس 1 إلى الشمس 15')!)).toBe(0);
    expect(derivedMemorizedJuz(parseNotesRange('من الملك 1 إلى النبأ 20')!)).toBe(29);
  });
});

describe('صيغة نموذج تقرير المعلمين (أكتوبر 2026)', () => {
  it('آخر ما وصل إليه إلى عمود «إلى»، والأجزاء المحفوظة، والمنهج، والعمر يبقى ملاحظة', () => {
    const r = parseNotesRange('المنهج: حفظ · آخر ما وصل إليه: القيامة 19 · الأجزاء المحفوظة: 1 · العمر: 12');
    expect(r).toMatchObject({ curriculum: 'حفظ', memorized: 1, rest: 'العمر: 12', issues: [] });
    expect(formatEnd(r!.to)).toBe('القيامة 19');
    expect(formatEnd(r!.from)).toBe('');
  });
  it('اسم السورة ملتصقاً بالرقم، و«تمت» = آخر السورة', () => {
    expect(formatEnd(parseNotesRange('آخر ما وصل إليه: النساء14')!.to)).toBe('النساء 14');
    expect(formatEnd(parseNotesRange('آخر ما وصل إليه: القيامة تمت')!.to)).toBe('القيامة 40');
    expect(formatEnd(parseNotesRange('آخر ما وصل إليه: ص 28')!.to)).toBe('ص 28');
  });
  it('ما ليس سورة يبقى ملاحظة', () => {
    const r = parseNotesRange('المنهج: تلاوة · آخر ما وصل إليه: تلاوة جزء عم');
    expect(r).toMatchObject({ curriculum: 'تلاوة', rest: 'آخر ما وصل إليه: تلاوة جزء عم' });
    expect(r!.to.surah).toBe('');
  });
});

describe('الإصلاح الآلي الآمن (D173)', () => {
  it('«تمت» بعد السورة = آخر آياتها، في صيغة النطاق أيضاً', () => {
    const r = parseNotesRange('من ق 1 إلى ق تمت');
    expect(r?.issues).toEqual([]);
    expect(formatEnd(r!.to)).toBe('ق 45');
  });
  it('الاسم المكرر يُقرأ مرة واحدة', () => {
    const r = parseNotesRange('من الزمر الزمر 1 إلى الزمر 20');
    expect(r?.issues).toEqual([]);
    expect(formatEnd(r!.from)).toBe('الزمر 1');
  });
  it('«سبا» تطابق «سبأ»', () => expect(parseNotesRange('من سبا 1 إلى سبا تمت')?.issues).toEqual([]));
});

describe('الإصلاح الآلي الآمن: الأقواس والفواصل (D173)', () => {
  it('الآية بين قوسين', () => {
    expect(formatEnd(parseNotesRange('من الناس(1) إلى الفلق( 5)')!.to)).toBe('الفلق 5');
    expect(parseNotesRange('من الناس(1) إلى الفلق( 5)')?.issues).toEqual([]);
  });
  it('فاصل قبل الآية', () => {
    const r = parseNotesRange('من البقرة - 1 إلى البقرة، آية 25');
    expect(r?.issues).toEqual([]);
    expect(formatEnd(r!.from)).toBe('البقرة 1');
    expect(formatEnd(r!.to)).toBe('البقرة 25');
  });
  it('دروس القراءة العربية ليست سوراً (تبقى ملاحظة للتصحيح)', () => {
    expect(parseNotesRange('من قراءة عربية (درس السكون) إلى حروف الهجاء')?.issues[0]).toContain('غير معروفة');
  });
});
