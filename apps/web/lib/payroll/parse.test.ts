import { describe, expect, it } from 'vitest';
import { guessCenter, parseCurrency, parseFrequency } from './parse';

describe('ملف رواتب المالك (D119)', () => {
  it('طريقة الصرف كما كُتبت في الملف', () => {
    expect(parseFrequency('شهرياً')).toEqual({ frequency: 'monthly', every_months: null });
    expect(parseFrequency('كل 3 شهور')).toEqual({ frequency: 'every_n', every_months: 3 });
    expect(parseFrequency('كل ٣ أشهر')).toEqual({ frequency: 'every_n', every_months: 3 });
    expect(parseFrequency('عند تخريج طالبة')).toEqual({ frequency: 'per_graduate', every_months: null });
    expect(parseFrequency('أحياناً')).toBeNull();
  });
  it('العملة', () => {
    expect(parseCurrency('شيكل')).toBe('ILS');
    expect(parseCurrency('دولار')).toBe('USD');
    expect(parseCurrency('usd')).toBe('USD');
  });
  it('أسماء المراكز في الملف تُطابَق بمراكز الموقع', () => {
    const centers = [
      { id: 'abu', name: 'مركز أبو الدرداء' },
      { id: 'um', name: 'مركز أم الدرداء' },
      { id: 'fz', name: 'مركز فاطمة الزهراء أم الدرداء' },
      { id: 'fzb', name: 'مركز فاطمة الزهراء أم الدرداء (بنين)' },
    ];
    expect(guessCenter('أبو الدرداء', centers)).toBe('abu');
    expect(guessCenter('أم الدرداء', centers)).toBe('um');
    expect(guessCenter('مركز فاطمة أم الدرداء (نساء)', centers)).toBe('fz');
    expect(guessCenter('مركز فاطمة أم الدرداء للبنين', centers)).toBe('fzb');
  });
});
