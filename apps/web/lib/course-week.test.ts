import { describe, expect, it } from 'vitest';
import { countsOf, findSurah, markOf, suggestSurahs, weekStatusText } from './course-week';
import { SURAHS } from './quran';

describe('حضور أسبوع الدورة', () => {
  it('الحالة والعددان يتبادلان', () => {
    expect(countsOf({ status: 'present', missed: 0 }, 2)).toEqual({ days_present: 2, days_absent: 0 });
    expect(countsOf({ status: 'absent', missed: 0 }, 2)).toEqual({ days_present: 0, days_absent: 2 });
    expect(countsOf({ status: 'partial', missed: 1 }, 2)).toEqual({ days_present: 1, days_absent: 1 });
    for (const m of [{ status: 'present', missed: 0 }, { status: 'absent', missed: 0 }, { status: 'partial', missed: 2 }] as const) {
      expect(markOf(countsOf(m, 3))).toEqual(m);
    }
  });
  it('جزئي غير ممكن أو طالب بلا حالة: لا يُحفظ', () => {
    expect(countsOf({ status: 'partial', missed: 1 }, 1)).toBeNull();
    expect(countsOf({ status: 'partial', missed: 2 }, 2)).toBeNull();
    expect(countsOf(null, 2)).toBeNull();
    expect(countsOf({ status: 'present', missed: 0 }, 0)).toBeNull();
    expect(countsOf({ status: 'present', missed: 0 }, 8)).toBeNull();
    expect(markOf({ days_present: 0, days_absent: 0 })).toBeNull();
  });
  it('النص', () => {
    expect(weekStatusText({ days_present: 1, days_absent: 1 })).toBe('جزئي (غاب 1 من 2)');
    expect(weekStatusText({ days_present: 2, days_absent: 0 })).toBe('حاضر');
    expect(weekStatusText(null)).toBeNull();
  });
});

describe('إكمال اسم السورة', () => {
  it('«الب» و«بق» و«سورة البق» تقترح البقرة أولاً', () => {
    for (const q of ['الب', 'بق', 'سورة البق', 'البقره']) expect(suggestSurahs(q)[0]?.number, q).toBe(2);
  });
  it('الهمزات لا تمنع المطابقة', () => {
    expect(suggestSurahs('الانع')[0]?.number).toBe(6);
    expect(suggestSurahs('ال عم')[0]?.number).toBe(3);
  });
  it('فارغ أو غير موجود: لا اقتراح', () => {
    expect(suggestSurahs('  ')).toEqual([]);
    expect(suggestSurahs('زززز')).toEqual([]);
  });
  it('كل سورة تُعرف باسمها', () => {
    for (const s of SURAHS) expect(findSurah(s.name)?.number, s.name).toBe(s.number);
    expect(findSurah('بقرة')?.number).toBe(2);
    expect(findSurah('الب')).toBeNull();
  });
});
