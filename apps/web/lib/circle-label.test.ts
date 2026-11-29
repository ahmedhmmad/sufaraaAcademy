import { describe, expect, it } from 'vitest';
import { circleLabel } from './circle-label';

describe('اسم الدورة مع اسمها الفرعي', () => {
  it('«الاسم الرئيسي - الفرعي»', () => {
    expect(circleLabel('دورة القراءة العربية', 'الثامن أ')).toBe('دورة القراءة العربية - الثامن أ');
    expect(circleLabel('دورة القراءة العربية', '  التاسع أ ')).toBe('دورة القراءة العربية - التاسع أ');
  });

  it('بلا اسم فرعي: الاسم وحده', () => {
    expect(circleLabel('حلقة أ', null)).toBe('حلقة أ');
    expect(circleLabel('حلقة أ', ' ')).toBe('حلقة أ');
    expect(circleLabel('حلقة أ')).toBe('حلقة أ');
  });
});
