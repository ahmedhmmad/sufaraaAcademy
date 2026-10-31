import { randomBytes } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { decryptPii, encryptPii, lastFour, normalizeNationalId } from './pii';

const K = randomBytes(32).toString('base64');
const OTHER = randomBytes(32).toString('base64');

describe('تشفير رقم الهوية (D29/D82)', () => {
  it('ذهاب وإياب', () => expect(decryptPii(encryptPii('29001011234567', K), K)).toBe('29001011234567'));
  it('كل تشفير مختلف (IV عشوائي) ولا يكشف النص', () => {
    const a = encryptPii('29001011234567', K);
    expect(a).not.toBe(encryptPii('29001011234567', K));
    expect(a).not.toContain('2900101');
    expect(a.startsWith('v1:')).toBe(true);
  });
  it('مفتاح خاطئ: خطأ لا قيمة', () => expect(() => decryptPii(encryptPii('123456', K), OTHER)).toThrow());
  it('نص معدَّل: خطأ (سلامة GCM)', () => {
    const t = encryptPii('123456', K).split(':');
    t[3] = Buffer.from('999999').toString('base64url');
    expect(() => decryptPii(t.join(':'), K)).toThrow();
  });
  it('مفتاح مفقود أو بطول خاطئ: خطأ صريح', () => {
    expect(() => encryptPii('1', '')).toThrow(/PII_ENCRYPTION_KEY/);
    expect(() => encryptPii('1', Buffer.alloc(16).toString('base64'))).toThrow(/32/);
  });
  it('التطبيع وآخر أربع', () => {
    expect(normalizeNationalId(' 290-0101 1234567 ')).toBe('29001011234567');
    expect(normalizeNationalId('a1234567')).toBe('A1234567');
    expect(normalizeNationalId('  ')).toBeNull();
    expect(() => normalizeNationalId('****4567')).toThrow();
    expect(() => normalizeNationalId('12')).toThrow();
    expect(lastFour('29001011234567')).toBe('4567');
  });
});
