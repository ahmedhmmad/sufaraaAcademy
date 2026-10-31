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
    expect(gateFor({ ...base, mfa_pending: true, profile: { ...base.profile!, must_change_password: true } })).toBe(
      '/change-password',
    );
  });
  it('D77: دور عام لم يفعّل MFA: يمر دون طلب رمز', () => {
    expect(gateFor({ ...base, global_roles: ['admin'] })).toBeNull();
    // حتى لو أعادت قاعدة قديمة mfa_required = true، لا إلزام
    expect(gateFor({ ...base, mfa_required: true, global_roles: ['admin'] })).toBeNull();
  });
  it('من فعّل MFA لحسابه وجلسته aal1: صفحة الرمز', () => {
    expect(gateFor({ ...base, mfa_pending: true })).toBe('/mfa');
  });
  it('من فعّل MFA وأدخل الرمز (aal2): يمر', () => {
    expect(gateFor({ ...base, mfa_pending: true, aal: 'aal2' })).toBeNull();
  });
  it('مستخدم عادي: يمر', () => {
    expect(gateFor(base)).toBeNull();
  });
});
