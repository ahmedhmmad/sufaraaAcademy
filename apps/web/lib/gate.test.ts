import { describe, expect, it } from 'vitest';
import { gateFor, type MeSummary } from './gate';

const base: MeSummary = {
  profile: { active: true, must_change_password: false, full_name: 'س' },
  global_roles: [],
  memberships: [],
  mfa_required: false,
  aal: 'aal1',
};

describe('gateFor', () => {
  it('بلا جلسة أو ملف: تسجيل الدخول', () => {
    expect(gateFor(null)).toBe('/login');
    expect(gateFor({ ...base, profile: null })).toBe('/login');
  });
  it('الحساب المعطل: تسجيل الدخول', () => {
    expect(gateFor({ ...base, profile: { ...base.profile!, active: false } })).toBe('/login');
  });
  it('كلمة مرور مؤقتة: التغيير أولاً، قبل MFA', () => {
    expect(gateFor({ ...base, mfa_required: true, profile: { ...base.profile!, must_change_password: true } })).toBe(
      '/change-password',
    );
  });
  it('دور عام بلا aal2: صفحة MFA', () => {
    expect(gateFor({ ...base, mfa_required: true, global_roles: ['admin'] })).toBe('/mfa');
  });
  it('دور عام بـ aal2: يمر', () => {
    expect(gateFor({ ...base, mfa_required: true, aal: 'aal2' })).toBeNull();
  });
  it('مستخدم عادي: يمر', () => {
    expect(gateFor(base)).toBeNull();
  });
});
