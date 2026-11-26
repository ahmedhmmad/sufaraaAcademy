import { randomBytes } from 'node:crypto';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { hashNationalId } from '@/lib/server/pii';

process.env.PII_ENCRYPTION_KEY = randomBytes(32).toString('base64');

const userRpc = vi.fn();
vi.mock('@/lib/server/user-client', () => ({ createUserClient: () => ({ rpc: userRpc }) }));

const { POST } = await import('./route');

const CIRCLE = 'c1000000-0000-4000-8000-00000000000a';
const ctx = (id = CIRCLE) => ({ params: Promise.resolve({ id }) });
const req = (body: unknown) =>
  new Request('http://x', { method: 'POST', headers: { authorization: 'Bearer t', 'content-type': 'application/json' }, body: JSON.stringify(body) });

beforeEach(() => {
  vi.clearAllMocks();
  userRpc.mockResolvedValue({ data: { found: false }, error: null });
});

describe('POST /api/v1/circles/{id}/find-student (D186)', () => {
  it('يرسل بصمة الرقم المطبَّع واسم الدخول بصفة المستخدم، لا الرقم إلى القاعدة إلا اسماً للدخول', async () => {
    const res = await POST(req({ national_id: ' 1000-000 001 ' }), ctx());
    expect(res.status).toBe(200);
    expect(userRpc).toHaveBeenCalledWith('teacher_find_student', {
      p_circle: CIRCLE,
      p_username: '1000000001',
      p_hash: hashNationalId('1000000001'),
    });
    expect(res.headers.get('cache-control')).toContain('no-store');
  });

  it('رقم غير صالح يُرفض قبل القاعدة', async () => {
    const res = await POST(req({ national_id: 'ab' }), ctx());
    expect(res.status).toBe(422);
    expect(userRpc).not.toHaveBeenCalled();
  });

  it('معرّف حلقة غير صالح يُرفض', async () => {
    const res = await POST(req({ national_id: '1000000001' }), ctx('x'));
    expect(res.status).toBe(422);
  });

  it('رفض القاعدة يُعاد كما هو', async () => {
    userRpc.mockResolvedValue({ data: null, error: { code: 'P0001', message: 'forbidden', details: '{"permission":"students.teacher_edit"}' } });
    const res = await POST(req({ national_id: '1000000001' }), ctx());
    expect(res.status).toBeGreaterThanOrEqual(400);
  });
});
