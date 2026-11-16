import { describe, expect, it } from 'vitest';
import { describeStart, nextAfter, nextStartFromNotes } from './next-start';

describe('nextAfter', () => {
  it('أمامي: الآية التالية، وبعد آخر السورة أول التالية', () => {
    expect(nextAfter(46, 5, false)).toEqual({ surah: 46, ayah: 6 });
    expect(nextAfter(1, 7, false)).toEqual({ surah: 2, ayah: 1 });
    expect(nextAfter(114, 6, false)).toBeNull();
  });
  it('عكسي: بعد آخر السورة أول السورة السابقة', () => {
    expect(nextAfter(72, 5, true)).toEqual({ surah: 72, ayah: 6 });
    expect(nextAfter(114, 6, true)).toEqual({ surah: 113, ayah: 1 });
    expect(nextAfter(1, 7, true)).toBeNull();
  });
  it('يرفض آية خارج السورة', () => {
    expect(nextAfter(1, 8, false)).toBeNull();
    expect(nextAfter(200, 1, false)).toBeNull();
  });
});

describe('nextStartFromNotes', () => {
  it('من نطاق مكتوب في الملاحظات', () => {
    const n = nextStartFromNotes('من الفتح 24 إلى الأحقاف 5 · الحفظ ممتاز');
    expect(n).toMatchObject({ surah: 46, ayah: 6, descending: true, after: 'إلى الأحقاف 5' }); // الفتح (48) قبل الأحقاف (46) في المسار: عكسي
    expect(describeStart(n!)).toBe('الأحقاف 6');
    expect(nextStartFromNotes('من الأحقاف 1 إلى الأحقاف 5')).toMatchObject({ surah: 46, ayah: 6, descending: false });
  });
  it('عكسي من عمّ', () => {
    expect(nextStartFromNotes('من الناس 1 إلى الجن 5')).toMatchObject({ surah: 72, ayah: 6, descending: true });
  });
  it('لا اقتراح إن كانت الآية ناقصة أو النطاق خاطئاً أو لا نطاق', () => {
    expect(nextStartFromNotes('من التكوير إلى النبأ')).toBeNull();
    expect(nextStartFromNotes('من الناس 1 إلى العصر 9')).toBeNull();
    expect(nextStartFromNotes('طالبة جديدة')).toBeNull();
    expect(nextStartFromNotes(null)).toBeNull();
  });
});
