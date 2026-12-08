import { describe, expect, it } from 'vitest';
import { DEFAULT_BANDS, gradeBandsError, normalizeBands } from './grade-bands';

describe('تقديرات القالب (grade bands)', () => {
  it('التقديرات الافتراضية صحيحة', () => {
    expect(gradeBandsError(DEFAULT_BANDS, 60)).toBeNull();
  });
  it('يلزم تقدير يبدأ من 0', () => {
    expect(gradeBandsError([{ min: 50, label: 'ناجح' }], 50)).toMatch(/0/);
  });
  it('اسم التقدير مطلوب والحد بين 0 و100 وغير مكرر', () => {
    expect(gradeBandsError([{ min: 0, label: ' ' }], 50)).not.toBeNull();
    expect(gradeBandsError([{ min: 0, label: 'أ' }, { min: 120, label: 'ب' }], 50)).not.toBeNull();
    expect(gradeBandsError([{ min: 0, label: 'أ' }, { min: 0, label: 'ب' }], 50)).not.toBeNull();
    expect(gradeBandsError([{ min: 0, label: 'أ' }, { min: '' as unknown as number, label: 'ب' }], 50)).not.toBeNull();
  });
  it('درجة النجاح بين 0 و100', () => {
    expect(gradeBandsError(DEFAULT_BANDS, 101)).not.toBeNull();
    expect(gradeBandsError(DEFAULT_BANDS, Number.NaN)).not.toBeNull();
  });
  it('التطبيع: أرقام ونص مشذّب مرتب تنازلياً', () => {
    expect(normalizeBands([{ min: '0' as unknown as number, label: ' راسب ' }, { min: 90, label: 'ممتاز' }])).toEqual([
      { min: 90, label: 'ممتاز' },
      { min: 0, label: 'راسب' },
    ]);
  });
});
