import { beforeEach, describe, expect, it, vi } from 'vitest';

// عملاء Supabase مزيَّفون: هوية التوكن، والتحقق من الكلمة الحالية، وعمليات الخادم
const getUser = vi.fn();
const signInWithPassword = vi.fn();
const updateUserById = vi.fn();
const rpc = vi.fn();

vi.mock('@/lib/server/user-client', () => ({
  createUserClient: () => ({ auth: { getUser } }),
  createAnonClient: () => ({ auth: { signInWithPassword } }),
}));
vi.mock('@/lib/server/admin-client', () => ({
  createAdminClient: () => ({ auth: { admin: { updateUserById } }, rpc }),
}));

const { POST } = await import('./route');

const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString('base64url');
const tokenWith = (claims: object) => `${b64({ alg: 'HS256' })}.${b64(claims)}.sig`;
const USER = { id: 'u-1', email: 'teacher.one@users.academy.local', factors: [] as { status: string }[] };

function call(body: unknown, token = tokenWith({ aal: 'aal1', session_id: 'sess-1', sub: USER.id })) {
  return POST(
    new Request('http://x/api/v1/me/password', {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify(body),
    }),
  );
}

beforeEach(() => {
  vi.clearAllMocks();
  getUser.mockResolvedValue({ data: { user: USER }, error: null });
  signInWithPassword.mockResolvedValue({ data: {}, error: null });
  updateUserById.mockResolvedValue({ error: null });
  rpc.mockResolvedValue({ data: null, error: null });
});

describe('POST /api/v1/me/password', () => {
  it('يتطلب كلمة المرور الحالية', async () => {
    const res = await call({ new_password: 'New-Pass#123' });
    expect(res.status).toBe(422);
    expect(updateUserById).not.toHaveBeenCalled();
  });

  it('كلمة حالية خاطئة: 422 بسبب واضح، ولا تغيير', async () => {
    signInWithPassword.mockResolvedValue({ data: {}, error: { status: 400, message: 'Invalid login credentials' } });
    const res = await call({ current_password: 'wrong', new_password: 'New-Pass#123' });
    expect(res.status).toBe(422);
    expect((await res.json()).details.reason).toBe('wrong_current_password');
    expect(updateUserById).not.toHaveBeenCalled();
  });

  it('التحقق بالبريد نفسه المستخرج من التوكن (لا من الجسم)', async () => {
    await call({ current_password: 'Temp-123', new_password: 'New-Pass#123' });
    expect(signInWithPassword).toHaveBeenCalledWith({ email: USER.email, password: 'Temp-123' });
  });

  it('النجاح: يغيّر الكلمة، ويمسح الإجبار، ويُنهي الجلسات الأخرى ويُبقي الحالية', async () => {
    const res = await call({ current_password: 'Temp-123', new_password: 'New-Pass#123' });
    expect(res.status).toBe(200);
    expect(updateUserById).toHaveBeenCalledWith(USER.id, { password: 'New-Pass#123' });
    expect(rpc).toHaveBeenCalledWith('admin_clear_must_change_password', { p_user: USER.id });
    expect(rpc).toHaveBeenCalledWith('admin_revoke_other_sessions', { p_user: USER.id, p_keep: 'sess-1' });
  });

  it('الكلمة الجديدة نفسها الحالية: مرفوضة', async () => {
    const res = await call({ current_password: 'Same-Pass#1', new_password: 'Same-Pass#1' });
    expect(res.status).toBe(422);
    expect((await res.json()).details.reason).toBe('same_password');
  });

  it('D170: الكلمة الافتراضية الموحَّدة لا تُختار كلمةً جديدة', async () => {
    const prev = process.env.DEFAULT_TEMP_PASSWORD;
    process.env.DEFAULT_TEMP_PASSWORD = 'Sufaraa2026';
    try {
      const res = await call({ current_password: 'Temp-123', new_password: 'Sufaraa2026' });
      expect(res.status).toBe(422);
      expect((await res.json()).details.reason).toBe('default_password');
      expect(updateUserById).not.toHaveBeenCalled();
    } finally {
      if (prev === undefined) delete process.env.DEFAULT_TEMP_PASSWORD;
      else process.env.DEFAULT_TEMP_PASSWORD = prev;
    }
  });

  it('D77: من فعّل التحقق بخطوتين ولم يُدخل رمزه (aal1): mfa_required', async () => {
    getUser.mockResolvedValue({ data: { user: { ...USER, factors: [{ status: 'verified' }] } }, error: null });
    const res = await call({ current_password: 'Temp-123', new_password: 'New-Pass#123' });
    expect(res.status).toBe(403);
    expect((await res.json()).code).toBe('mfa_required');
    expect(updateUserById).not.toHaveBeenCalled();
  });

  it('D77: ومن فعّله وجلسته aal2: يغيّر', async () => {
    getUser.mockResolvedValue({ data: { user: { ...USER, factors: [{ status: 'verified' }] } }, error: null });
    const res = await call({ current_password: 'Temp-123', new_password: 'New-Pass#123' }, tokenWith({ aal: 'aal2', session_id: 's-2' }));
    expect(res.status).toBe(200);
  });

  it('D77: ومن لم يفعّله لا يُطلب منه شيء (aal1 تكفي)', async () => {
    const res = await call({ current_password: 'Temp-123', new_password: 'New-Pass#123' });
    expect(res.status).toBe(200);
  });

  it('تجاوز المعدل في التحقق: 429', async () => {
    signInWithPassword.mockResolvedValue({ data: {}, error: { status: 429, message: 'rate' } });
    const res = await call({ current_password: 'x', new_password: 'New-Pass#123' });
    expect(res.status).toBe(429);
  });

  it('توكن غير صالح: 401', async () => {
    getUser.mockResolvedValue({ data: { user: null }, error: { message: 'bad' } });
    const res = await call({ current_password: 'x', new_password: 'New-Pass#123' });
    expect(res.status).toBe(401);
  });
});
