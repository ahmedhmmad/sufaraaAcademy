import { describe, expect, it } from 'vitest';
import { CODE128_PATTERNS, code128Svg, code128Values } from './barcode128';

const sum = (p: string) => [...p].reduce((s, c) => s + Number(c), 0);

describe('باركود Code 128 (D124)', () => {
  it('الجدول القياسي: 107 رموز، كل رمز 11 وحدة والإيقاف 13، وكلها مختلفة', () => {
    expect(CODE128_PATTERNS).toHaveLength(107);
    CODE128_PATTERNS.slice(0, 106).forEach((p) => expect(sum(p)).toBe(11));
    expect(sum(CODE128_PATTERNS[106]!)).toBe(13);
    expect(new Set(CODE128_PATTERNS).size).toBe(107);
  });
  it('رمز التحقق: البدء B ثم القيم ثم المجموع ثم الإيقاف', () => {
    // «AB»: A=33، B=34؛ المجموع (104 + 33×1 + 34×2) % 103 = 205 % 103 = 102
    expect(code128Values('AB')).toEqual([104, 33, 34, 102, 106]);
  });
  it('SVG بعدد الأشرطة الصحيح', () => {
    const svg = code128Svg('PHQGY2P45LZ5F5YLYLLNDNKMHG');
    // كل رمز 3 أشرطة، والإيقاف 4: (1 + 26 + 1) × 3 + 4
    expect(svg.match(/<rect /g)).toHaveLength(28 * 3 + 4);
  });
});
