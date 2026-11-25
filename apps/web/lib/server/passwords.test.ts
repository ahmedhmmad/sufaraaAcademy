import { describe, expect, it } from 'vitest';
import { defaultTempPassword, generateTempPassword, startingPassword } from './passwords';

describe('كلمة المرور المؤقتة', () => {
  it('بالطول المطلوب وبلا أحرف ملتبسة', () => {
    for (let i = 0; i < 200; i++) {
      const p = generateTempPassword(12);
      expect(p).toHaveLength(12);
      expect(p).not.toMatch(/[0O1lI]/);
    }
  });

  it('عشوائية: لا تتكرر في 500 توليد', () => {
    const set = new Set(Array.from({ length: 500 }, () => generateTempPassword()));
    expect(set.size).toBe(500);
  });

  it('ترفض الأطوال القصيرة', () => expect(() => generateTempPassword(6)).toThrow());
});
describe('كلمة البداية (D170)', () => {
  it('الافتراضية من المتغير إن كانت 8 أحرف فأكثر', () => {
    expect(defaultTempPassword('Sufaraa2026')).toBe('Sufaraa2026');
    expect(defaultTempPassword(' short ')).toBeNull();
    expect(defaultTempPassword(undefined)).toBeNull();
  });
  it('الحساب بدور عام يبقى بكلمة عشوائية، وغيره بالافتراضية', () => {
    const prev = process.env.DEFAULT_TEMP_PASSWORD;
    process.env.DEFAULT_TEMP_PASSWORD = 'Sufaraa2026';
    try {
      expect(startingPassword(false)).toBe('Sufaraa2026');
      expect(startingPassword(true)).not.toBe('Sufaraa2026');
      expect(startingPassword(true)).toHaveLength(12);
    } finally {
      if (prev === undefined) delete process.env.DEFAULT_TEMP_PASSWORD;
      else process.env.DEFAULT_TEMP_PASSWORD = prev;
    }
  });
  it('بلا متغير: عشوائية للجميع', () => {
    const prev = process.env.DEFAULT_TEMP_PASSWORD;
    delete process.env.DEFAULT_TEMP_PASSWORD;
    try {
      expect(startingPassword(false)).toHaveLength(12);
    } finally {
      if (prev !== undefined) process.env.DEFAULT_TEMP_PASSWORD = prev;
    }
  });
});
