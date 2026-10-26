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

describe('pagesToQuarters', () => {
  it('يقبل مضاعفات الربع فقط', () => {
    expect(pagesToQuarters('0.25')).toBe(1);
    expect(pagesToQuarters('1.5')).toBe(6);
    expect(pagesToQuarters('2')).toBe(8);
    expect(pagesToQuarters('0,75')).toBe(3);
  });
  it('يرفض غير الصالح', () => {
    for (const bad of ['', '0', '-1', '0.3', 'abc', '1.1']) expect(pagesToQuarters(bad)).toBeNull();
  });
});
