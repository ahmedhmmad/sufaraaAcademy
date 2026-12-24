import { describe, expect, it } from 'vitest';
import { matchesKindFilter } from './teaching-kind-filter';

describe('تصفية الطاقم بصفة المعلم', () => {
  it('بلا تصفية: الكل، ومنهم من ليس معلماً', () => {
    expect(matchesKindFilter(undefined, '')).toBe(true);
    expect(matchesKindFilter(['hifz'], undefined)).toBe(true);
  });
  it('«فقط» تستثني من يجمع بينهما', () => {
    expect(matchesKindFilter(['hifz'], 'hifz')).toBe(true);
    expect(matchesKindFilter(['course', 'hifz'], 'hifz')).toBe(false);
    expect(matchesKindFilter(['course'], 'course')).toBe(true);
    expect(matchesKindFilter(['course', 'hifz'], 'course')).toBe(false);
  });
  it('من يجمع بينهما', () => {
    expect(matchesKindFilter(['course', 'hifz'], 'both')).toBe(true);
    expect(matchesKindFilter(['course'], 'both')).toBe(false);
  });
  it('غير المعلم لا يظهر مع أي تصفية', () => {
    expect(matchesKindFilter(undefined, 'hifz')).toBe(false);
  });
});
