import { beforeEach, describe, expect, it, vi } from 'vitest';

const jwt = (claims: Record<string, unknown>) => `h.${Buffer.from(JSON.stringify(claims)).toString('base64url')}.s`;
const cookieAal = vi.fn(async () => ({ data: { currentLevel: 'aal1', nextLevel: 'aal1' } }));
const cookieClient = { auth: { getUser: vi.fn(async () => ({ data: { user: { id: 'cookie-user' } } })), mfa: { getAuthenticatorAssuranceLevel: cookieAal } } };
let factors: { status: string }[] = [];
const tokenClient = {
  auth: {
    getUser: vi.fn(async (t: string) => (t.startsWith('bad') ? { data: { user: null }, error: new Error('bad') } : { data: { user: { id: 'token-user', factors } }, error: null })),
  },
};
const createUserClient = vi.fn((_t: string) => tokenClient);
vi.mock('@/lib/supabase/server', () => ({ createSupabaseServer: vi.fn(async () => cookieClient) }));
vi.mock('./user-client', () => ({ createUserClient: (t: string) => createUserClient(t) }));

const { bearerToken, requestSession, sessionCookieFromToken, tokenAal } = await import('./request-session');
const req = (auth?: string) => new Request('http://x/api', { headers: auth ? { authorization: auth } : {} });

describe('جلسة الطلب: توكن التطبيق أو كوكي الويب (D158)', () => {
  beforeEach(() => {
    createUserClient.mockClear();
    factors = [];
  });
  it('التوكن أولاً، بعميل بصلاحية صاحبه', async () => {
    const t = jwt({ aal: 'aal1' });
    const s = await requestSession(req(`Bearer ${t}`));
    expect(createUserClient).toHaveBeenCalledWith(t);
    expect(s.user?.id).toBe('token-user');
    expect(s.supabase).toBe(tokenClient);
    expect(s.mfaOk).toBe(true);
  });
  it('توكن غير صالح: لا مستخدم (ولا رجوع إلى الكوكي)', async () => {
    expect((await requestSession(req('Bearer bad.x.y'))).user).toBeNull();
  });
  it('بلا توكن: كوكي الويب كما كان', async () => {
    const s = await requestSession(req());
    expect(createUserClient).not.toHaveBeenCalled();
    expect(s.user?.id).toBe('cookie-user');
  });
  it('من فعّل التحقق بخطوتين: توكن aal1 لا يكفي، وaal2 يكفي (لا يُفترض النجاح بلا جلسة محفوظة)', async () => {
    factors = [{ status: 'verified' }];
    expect((await requestSession(req(`Bearer ${jwt({ aal: 'aal1' })}`))).mfaOk).toBe(false);
    expect((await requestSession(req(`Bearer ${jwt({})}`))).mfaOk).toBe(false);
    expect((await requestSession(req(`Bearer ${jwt({ aal: 'aal2' })}`))).mfaOk).toBe(true);
    factors = [{ status: 'unverified' }];
    expect((await requestSession(req(`Bearer ${jwt({ aal: 'aal1' })}`))).mfaOk).toBe(true);
  });
  it('الكوكي: من مستوى الجلسة كما كان', async () => {
    cookieAal.mockResolvedValueOnce({ data: { currentLevel: 'aal1', nextLevel: 'aal2' } });
    expect((await requestSession(req())).mfaOk).toBe(false);
  });
  it('قراءة مستوى التوكن', () => {
    expect(tokenAal(jwt({ aal: 'aal2' }))).toBe('aal2');
    expect(tokenAal('garbage')).toBeNull();
  });
  it('كوكي متصفح PDF من توكن التطبيق بصيغة @supabase/ssr، بلا توكن تجديد', () => {
    const t = jwt({ aal: 'aal1', exp: 2000000000 });
    const c = sessionCookieFromToken(t, { id: 'u1' } as never, 'sb-auth');
    expect(c.name).toBe('sb-auth');
    expect(c.value.startsWith('base64-')).toBe(true);
    const s = JSON.parse(Buffer.from(c.value.slice(7), 'base64url').toString('utf8'));
    expect(s).toMatchObject({ access_token: t, token_type: 'bearer', expires_at: 2000000000, refresh_token: '', user: { id: 'u1' } });
    expect(c.value.length).toBeLessThan(3180);
  });
  it('قراءة التوكن من الترويسة', () => {
    expect(bearerToken(req('Bearer abc'))).toBe('abc');
    expect(bearerToken(req())).toBeNull();
  });
});
