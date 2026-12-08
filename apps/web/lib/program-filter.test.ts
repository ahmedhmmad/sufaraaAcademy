import { describe, expect, it } from 'vitest';
import { ofProgram, samePrograms } from './program-filter';
import { findOverlap } from './work-overlap';
import { quranIndex } from './quran';

const i = (s: number, a: number) => quranIndex(s, a)!;

describe('فصل التقدم بين البرامج (spec/106)', () => {
  it('null في أي طرف تحفيظ', () => {
    expect(samePrograms(null, 'hifz')).toBe(true);
    expect(samePrograms('hifz', null)).toBe(true);
    expect(samePrograms(null, null)).toBe(true);
    expect(samePrograms('tajweed_improvement', 'hifz')).toBe(false);
    expect(samePrograms('tajweed_improvement', null)).toBe(false);
    expect(samePrograms('tajweed_improvement', 'tajweed_improvement')).toBe(true);
  });

  it('عمل برنامج التجويد لا يُنبَّه بتداخله لطالب تحفيظ', () => {
    const past = [
      { kind: 'new_memorization', start: i(2, 1), end: i(2, 20), date: '2026-12-01', program: 'tajweed_improvement' },
      { kind: 'new_memorization', start: i(3, 1), end: i(3, 20), date: '2026-11-30', program: null },
    ];
    expect(findOverlap('new_memorization', i(2, 1), i(2, 25), ofProgram(past, 'hifz'))).toBeNull();
    expect(findOverlap('new_memorization', i(2, 1), i(2, 25), ofProgram(past, 'tajweed_improvement'))?.date).toBe('2026-12-01');
    expect(findOverlap('new_memorization', i(3, 5), i(3, 6), ofProgram(past, null))?.date).toBe('2026-11-30');
  });
});
