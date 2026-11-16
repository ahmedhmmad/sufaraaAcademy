import { describe, expect, it } from 'vitest';
import { formatQuarters, pagesToQuarters } from './quarters';

describe('formatQuarters', () => {
  it.each([
    [1, 'ربع صفحة'],
    [2, 'نصف صفحة'],
    [3, 'ثلاثة أرباع صفحة'],
    [4, 'صفحة'],
    [5, 'صفحة وربع'],
    [6, 'صفحة ونصف'],
    [8, 'صفحتان'],
    [10, 'صفحتان ونصف'],
    [12, '3 صفحات'],
    [40, '10 صفحات'],
    [44, '11 صفحة'],
    [80, '20 صفحة'],
  ])('%i أرباع', (q, expected) => expect(formatQuarters(q)).toBe(expected));
});

describe('formatQuarters كسور حرة', () => {
  it('يعرض الكسور', () => {
    expect(formatQuarters(1.2)).toBe('0.3 صفحة');
    expect(formatQuarters(6.5)).toBe('1.63 صفحة');
  });
});

describe('pagesToQuarters', () => {
  it('يقبل أي رقم موجب (الأرباع مساعدة فقط)', () => {
    expect(pagesToQuarters('0.25')).toBe(1);
    expect(pagesToQuarters('1.5')).toBe(6);
    expect(pagesToQuarters('2')).toBe(8);
    expect(pagesToQuarters('0,75')).toBe(3);
    expect(pagesToQuarters('0.3')).toBe(1.2);
    expect(pagesToQuarters('0.333')).toBe(1.332);
  });
  it('يرفض غير الصالح', () => {
    for (const bad of ['', '0', '-1', 'abc']) expect(pagesToQuarters(bad)).toBeNull();
  });
});
