import { describe, expect, it } from 'vitest';
import { gregorianDayLine, hijriLine } from './date-line';

describe('سطر التاريخ (D151)', () => {
  it('الميلادي باليوم', () => expect(gregorianDayLine('2026-11-22')).toBe('الأحد، 22 نوفمبر 2026م'));
  it('الموافق هجري بأم القرى', () => expect(hijriLine('2026-11-22')).toBe('12 جمادى الآخرة 1448هـ'));
  it('أول السنة الميلادية لا ينزاح يوماً', () => expect(gregorianDayLine('2027-01-01')).toBe('الجمعة، 1 يناير 2027م'));
});
