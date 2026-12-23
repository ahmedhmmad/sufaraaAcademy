import { describe, expect, it } from 'vitest';
import { hasPenalties, itemsError, itemsPayload, itemsTotal, liveResult, SUGGESTED_ITEMS } from './course-exam-items';

describe('تقسيم درجة اختبار الدورة (spec/120)', () => {
  it('المقترح مجموعه 100', () => {
    expect(itemsTotal(SUGGESTED_ITEMS)).toBe(100);
    expect(itemsError(SUGGESTED_ITEMS)).toBeNull();
  });
  it('يرفض مجموعاً غير 100 واسماً مكرراً أو فارغاً ودرجة صفراً', () => {
    expect(itemsError([{ label: 'أ', max: '30' }, { label: 'ب', max: '60' }])).toContain('90');
    expect(itemsError([{ label: 'أ', max: '50' }, { label: ' أ ', max: '50' }])).toBe('لا يتكرر اسم البند');
    expect(itemsError([{ label: ' ', max: '100' }])).toBe('اكتب اسم كل بند');
    expect(itemsError([{ label: 'أ', max: '0' }, { label: 'ب', max: '100' }])).toContain('«أ»');
    expect(itemsError([])).not.toBeNull();
  });
  it('كسور البنود لا تفسد المجموع، والأرقام العربية مقبولة', () => {
    expect(itemsError([{ label: 'أ', max: '33.3' }, { label: 'ب', max: '33.3' }, { label: 'ج', max: '33.4' }])).toBeNull();
    expect(itemsError([{ label: 'أ', max: '٤٠' }, { label: 'ب', max: '٦٠' }])).toBeNull();
  });
  it('ما يُرسل', () => {
    expect(itemsPayload('full', SUGGESTED_ITEMS)).toBeNull();
    expect(itemsPayload('items', [{ label: ' الاختبار  العملي ', max: '٦٠' }])).toEqual([{ label: 'الاختبار العملي', max: 60 }]);
  });
  const crit = { items: [{ key: 'i1', label: 'نظري', weight: 30, max: 30 }, { key: 'i2', label: 'عملي', weight: 70, max: 70 }], pass_mark: 60 };
  const bands = [{ min: 95, label: 'ممتاز مرتفع' }, { min: 90, label: 'ممتاز' }, { min: 60, label: 'مقبول' }, { min: 0, label: 'راسب' }];
  it('المعاينة: المجموع والتقدير عند اكتمال البنود فقط', () => {
    expect(liveResult(crit, bands, { i1: '28.5', i2: '66.5' })).toEqual({ total: 95, grade: 'ممتاز مرتفع', passed: true });
    expect(liveResult(crit, bands, { i1: '20', i2: '39' })?.passed).toBe(false);
    expect(liveResult(crit, bands, { i1: '20' })).toBeNull();
    expect(liveResult(crit, bands, { i1: '31', i2: '60' })).toBeNull();
  });
  it('الخصم للقوالب التي فيها خصم فقط', () => {
    expect(hasPenalties(crit)).toBe(false);
    expect(hasPenalties({ ...crit, penalties: { mistake: 0, hesitation: 0 } })).toBe(false);
    const p = { ...crit, penalties: { mistake: 1, hesitation: 0.5 } };
    expect(hasPenalties(p)).toBe(true);
    expect(liveResult(p, bands, { i1: '30', i2: '70' }, 2, 2)?.total).toBe(97);
  });
});
