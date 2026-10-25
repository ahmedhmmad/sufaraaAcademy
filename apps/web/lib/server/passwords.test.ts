import { describe, expect, it } from 'vitest';
import { generateTempPassword } from './passwords';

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
