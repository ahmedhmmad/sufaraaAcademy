import { describe, expect, it } from 'vitest';
import {
  isValidUsername,
  nationalIdToUsername,
  normalizeUsername,
  resolveLoginIdentifier,
  usernameToLoginEmail,
} from './identity';

describe('اسم المستخدم', () => {
  it('يُطبَّع إلى أحرف صغيرة بلا مسافات', () => {
    expect(normalizeUsername('  Ahmad.K23 ')).toBe('ahmad.k23');
    // D170: رقم الهوية بأرقام عربية
    expect(normalizeUsername(' ٤٠١٢٣٤٥٦٧ ')).toBe('401234567');
  });

  it.each(['ahmad.k23', 'a_b.c4', 'user1234'])('يقبل %s', (u) => expect(isValidUsername(u)).toBe(true));
  it.each(['abc', 'has space', 'UPPER', 'a@b.cd', 'x'.repeat(31), 'عربي123'])('يرفض %s', (u) =>
    expect(isValidUsername(u)).toBe(false),
  );

  it('يتحول إلى بريد اصطناعي موحد لكل الأنواع', () => {
    expect(usernameToLoginEmail('Ahmad.K23', 'sufraa.org')).toBe('ahmad.k23@users.sufraa.org');
  });
});

describe('تحديد طريقة الدخول', () => {
  const d = 'sufraa.org';
  it('بريد', () => expect(resolveLoginIdentifier(' Staff@Example.org ', d)).toEqual({ email: 'staff@example.org' }));
  it('رقم هوية بأرقام عربية (D170)', () => expect(resolveLoginIdentifier('٤٠١٢٣٤٥٦٧', d)).toEqual({ email: '401234567@users.sufraa.org' }));
  it('جوال E.164 يتحول إلى بريد اصطناعي بالبادئة المحجوزة', () =>
    expect(resolveLoginIdentifier('+201012345678', d)).toEqual({ email: 'tel.201012345678@users.sufraa.org' }));
  it('اسم يبدأ بالبادئة المحجوزة tel. غير صالح (يمنع التصادم مع حسابات الجوال)', () => {
    expect(isValidUsername('tel.201012345678')).toBe(false);
    expect(resolveLoginIdentifier('tel.201012345678', d)).toBeNull();
  });
  it('اسم مستخدم', () =>
    expect(resolveLoginIdentifier('Ahmad.K23', d)).toEqual({ email: 'ahmad.k23@users.sufraa.org' }));
  it('فارغ أو غير صالح', () => {
    expect(resolveLoginIdentifier('   ', d)).toBeNull();
    expect(resolveLoginIdentifier('a b', d)).toBeNull();
    expect(resolveLoginIdentifier('abc', d)).toBeNull();
  });
});


describe('اسم المستخدم من رقم الهوية (D170)', () => {
  it('أرقام عربية ومسافات وشرطات', () => expect(nationalIdToUsername(' ٤٠١-٢٣٤ ٥٦٧ ')).toBe('401234567'));
  it('جواز بأحرف: صغيرة', () => expect(nationalIdToUsername('AB12345')).toBe('ab12345'));
  it('علامات الاتجاه الخفية تُزال', () => expect(nationalIdToUsername('\u200f\u202a401234567\u202c\u200f')).toBe('401234567'));
  it('قصير أو فارغ: null', () => {
    expect(nationalIdToUsername('12')).toBeNull();
    expect(nationalIdToUsername('')).toBeNull();
  });
});
