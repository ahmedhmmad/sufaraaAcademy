import { describe, expect, it } from 'vitest';
import { normalizePhone } from './phone';

describe('أرقام الجوال كما تُكتب', () => {
  it('المحلي والدولي', () => {
    expect(normalizePhone('0599 123 456')).toEqual({ ok: true, value: '+970599123456' });
    expect(normalizePhone('00970599123456')).toEqual({ ok: true, value: '+970599123456' });
    expect(normalizePhone('+970599123456')).toEqual({ ok: true, value: '+970599123456' });
    expect(normalizePhone('970599123456')).toEqual({ ok: true, value: '+970599123456' });
    expect(normalizePhone('01012345678')).toEqual({ ok: true, value: '+201012345678' });
    expect(normalizePhone('٠٥٩٩١٢٣٤٥٦')).toEqual({ ok: true, value: '+970599123456' });
  });
  it('الفارغ لا شيء، وغير المفهوم خطأ', () => {
    expect(normalizePhone('  ')).toEqual({ ok: true, value: null });
    expect(normalizePhone('123')).toEqual({ ok: false });
    expect(normalizePhone('abc')).toEqual({ ok: false });
  });
});
