import { randomBytes } from 'node:crypto';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { decryptPii, encryptPii } from '@/lib/server/pii';

process.env.PII_ENCRYPTION_KEY = randomBytes(32).toString('base64');

// عميل المستخدم (التوكن والتفويض) وعميل الخادم (الحفظ والقراءة) مزيَّفان
const getUser = vi.fn();
const userRpc = vi.fn();
const adminRpc = vi.fn();
const studentLookup = vi.fn();
const inViewAs = vi.fn();

vi.mock('@/lib/supabase/server', () => ({ inViewAs }));

vi.mock('@/lib/server/user-client', () => ({ createUserClient: () => ({ auth: { getUser }, rpc: userRpc }) }));
vi.mock('@/lib/server/admin-client', () => ({
  createAdminClient: () => ({
    rpc: adminRpc,
    from: () => ({ select: () => ({ eq: () => ({ maybeSingle: studentLookup }) }) }),
  }),
}));

const { GET, PUT } = await import('./route');

const PERSON = '20000000-0000-4000-8000-000000000001';
const STUDENT = '51000000-0000-4000-8000-000000000001';
const ACTOR = 'actor-1';
const ctx = (id = PERSON) => ({ params: Promise.resolve({ id }) });
const req = (method: string, body?: unknown) =>
  new Request('http://x', { method, headers: { authorization: 'Bearer t', 'content-type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) });

beforeEach(() => {
  vi.clearAllMocks();
  inViewAs.mockResolvedValue(false);
  getUser.mockResolvedValue({ data: { user: { id: ACTOR } }, error: null });
  userRpc.mockResolvedValue({ data: true, error: null });
  adminRpc.mockResolvedValue({ data: null, error: null });
  studentLookup.mockResolvedValue({ data: null });
});

describe('PUT /api/v1/people/{id}/national-id', () => {
  it('يفوّض بصفة المستخدم ثم يحفظ نصاً مشفراً لا الرقم نفسه', async () => {
    const res = await PUT(req('PUT', { national_id: '290-0101-1234567' }), ctx());
    expect(res.status).toBe(200);
    expect(userRpc).toHaveBeenCalledWith('authorize_national_id', { p_person: PERSON, p_mode: 'write' });
    const args = adminRpc.mock.calls[0]![1];
    expect(adminRpc.mock.calls[0]![0]).toBe('admin_store_national_id');
    expect(args.p_actor).toBe(ACTOR);
    expect(args.p_last4).toBe('4567');
    expect(args.p_hash).toMatch(/^[0-9a-f]{64}$/);
    expect(args.p_token).not.toContain('2900101');
    expect(decryptPii(args.p_token)).toBe('29001011234567');
  });

  it('معرّف الطالب يُحوَّل إلى معرّف حسابه', async () => {
    studentLookup.mockResolvedValue({ data: { profile_id: PERSON } });
    await PUT(req('PUT', { national_id: '12345678' }), ctx(STUDENT));
    expect(userRpc).toHaveBeenCalledWith('authorize_national_id', { p_person: PERSON, p_mode: 'write' });
  });

  it('null يمسح الرقم', async () => {
    await PUT(req('PUT', { national_id: null }), ctx());
    expect(adminRpc.mock.calls[0]![1]).toMatchObject({ p_token: null, p_last4: null });
  });

  it('رفض التفويض: 403 ولا حفظ', async () => {
    userRpc.mockResolvedValue({ data: null, error: { code: 'P0001', message: 'forbidden', details: '{}' } });
    const res = await PUT(req('PUT', { national_id: '12345678' }), ctx());
    expect(res.status).toBe(403);
    expect(adminRpc).not.toHaveBeenCalled();
  });

  it('قيمة مقنَّعة أو غير صالحة: 422 ولا حفظ', async () => {
    const res = await PUT(req('PUT', { national_id: '******4567' }), ctx());
    expect(res.status).toBe(422);
    expect((await res.json()).details.reason).toBe('invalid_national_id');
    expect(adminRpc).not.toHaveBeenCalled();
  });

  it('توكن غير صالح: 401', async () => {
    getUser.mockResolvedValue({ data: { user: null }, error: { message: 'bad' } });
    expect((await PUT(req('PUT', { national_id: '12345678' }), ctx())).status).toBe(401);
  });
});

describe('GET /api/v1/people/{id}/national-id', () => {
  it('يفوّض للقراءة ثم يفك', async () => {
    adminRpc.mockResolvedValue({ data: encryptPii('29001011234567'), error: null });
    const res = await GET(req('GET'), ctx());
    expect(userRpc).toHaveBeenCalledWith('authorize_national_id', { p_person: PERSON, p_mode: 'read' });
    expect(await res.json()).toEqual({ national_id: '29001011234567' });
    expect(res.headers.get('cache-control')).toContain('no-store');
  });
  it('بلا رقم محفوظ: null', async () => {
    const res = await GET(req('GET'), ctx());
    expect(await res.json()).toEqual({ national_id: null });
  });
  it('بلا صلاحية قراءة: 403 ولا قراءة', async () => {
    userRpc.mockResolvedValue({ data: null, error: { code: 'P0001', message: 'forbidden', details: '{}' } });
    expect((await GET(req('GET'), ctx())).status).toBe(403);
    expect(adminRpc).not.toHaveBeenCalled();
  });

  it('في معاينة «عرض ك»: لا قراءة تُسجَّل باسم الموظف المعروض', async () => {
    inViewAs.mockResolvedValue(true);
    const res = await GET(req('GET'), ctx());
    expect(res.status).toBe(403);
    expect(adminRpc).not.toHaveBeenCalled();
  });
});
