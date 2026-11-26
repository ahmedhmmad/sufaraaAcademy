import { createRequire } from 'node:module';
import { describe, expect, it } from 'vitest';
import { BRAND, argb } from './brand';

// tailwind.config.cjs هو مصدر ألوان الواجهة: ألوان المخرجات يجب أن تطابقه
const tw = createRequire(import.meta.url)('../tailwind.config.cjs').theme.extend.colors;
const up = (s: string) => s.toUpperCase();

describe('ألوان الهوية (BRAND) تطابق إعدادات Tailwind', () => {
  it('الكحلي', () => {
    expect(BRAND.navy).toBe(up(tw.navy.DEFAULT));
    expect(BRAND.navyDeep).toBe(up(tw.navy[900]));
    expect(BRAND.navyLight).toBe(up(tw.navy[50]));
  });
  it('الذهبي', () => {
    expect(BRAND.gold).toBe(up(tw.gold.DEFAULT));
    expect(BRAND.goldLight).toBe(up(tw.gold[300]));
    expect(BRAND.goldDark).toBe(up(tw.gold[600]));
    expect(BRAND.goldText).toBe(up(tw.gold[700]));
    expect(BRAND.goldSoft).toBe(up(tw.gold.soft));
  });
  it('النصوص والحدود', () => {
    expect(BRAND.ink).toBe(up(tw.ink.DEFAULT));
    expect(BRAND.inkMuted).toBe(up(tw.ink.muted));
    expect(BRAND.line).toBe(up(tw.line.DEFAULT));
  });
  it('لون الحالة bad', () => expect(BRAND.bad).toBe(up(tw.bad.fg)));
  it('ARGB لـ exceljs', () => expect(argb(BRAND.gold)).toBe('FFC9972B'));
});
