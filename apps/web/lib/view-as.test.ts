import { describe, expect, it } from 'vitest';
import { authBlockedInViewAs, blockedInViewAs } from './view-as';

describe('«عرض ك»: ما يُمنع أثناء المعاينة (spec/118)', () => {
  it.each(['POST', 'put', 'PATCH', 'DELETE'])('%s ممنوع في كل مسار', (m) => {
    expect(blockedInViewAs(m, '/')).toBe(true);
    expect(blockedInViewAs(m, '/api/v1/users')).toBe(true);
  });
  it('القراءة مسموحة', () => {
    expect(blockedInViewAs('GET', '/students')).toBe(false);
    expect(blockedInViewAs('GET', '/api/v1/pdf')).toBe(false);
  });
  it('إلا التوقيع ورقم الهوية', () => {
    expect(blockedInViewAs('GET', '/api/v1/me/signature')).toBe(true);
    expect(blockedInViewAs('GET', '/api/v1/people/x/national-id')).toBe(true);
    expect(blockedInViewAs('GET', '/api/v1/people/x/cv')).toBe(false);
  });
  it('خدمة الدخول: التجديد والخروج فقط', () => {
    expect(authBlockedInViewAs('POST', 'https://a.b/auth/v1/token?grant_type=refresh_token')).toBe(false);
    expect(authBlockedInViewAs('POST', 'https://a.b/auth/v1/logout?scope=global')).toBe(false);
    expect(authBlockedInViewAs('GET', 'https://a.b/auth/v1/user')).toBe(false);
    expect(authBlockedInViewAs('PUT', 'https://a.b/auth/v1/user')).toBe(true);
    expect(authBlockedInViewAs('POST', 'https://a.b/auth/v1/factors')).toBe(true);
    expect(authBlockedInViewAs('POST', 'https://a.b/rest/v1/rpc/me')).toBe(false);
  });
});
