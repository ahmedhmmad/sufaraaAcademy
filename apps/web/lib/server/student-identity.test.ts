import { describe, expect, it, vi } from 'vitest';
import { AppError } from '@/lib/errors';
import type { AdminClient } from './admin-client';
import { completePendingIdentity } from './student-identity';

const DOMAIN = 'sufraa.org';
const PERSON = '20000000-0000-4000-8000-000000000031';

function fake({ pending = true, taken = false } = {}) {
  const admin = {
    auth: {
      admin: {
        getUserById: vi.fn().mockResolvedValue({ data: { user: { id: PERSON, email: 'tmp.0001@users.sufraa.org' } }, error: null }),
        updateUserById: vi.fn().mockResolvedValue({ error: null }),
      },
    },
    rpc: vi.fn().mockResolvedValue({ data: {}, error: null }),
    from: vi.fn((table: string) => {
      const q = {
        select: () => q,
        eq: () => q,
        neq: () => q,
        limit: () => Promise.resolve({ data: taken ? [{ id: 'other' }] : [], error: null }),
        maybeSingle: () => Promise.resolve({ data: table === 'students' ? { id: 's', pending_identity: pending } : null, error: null }),
      };
      return q;
    }),
  };
  return { admin, client: admin as unknown as AdminClient };
}

describe('completePendingIdentity (D228 ن-3)', () => {
  it('طالب مكتمل البيانات: لا شيء (حفظ هوية عادي)', async () => {
    const { admin, client } = fake({ pending: false });
    expect(await completePendingIdentity(client, DOMAIN, 'actor', PERSON, '400123456')).toBeNull();
    expect(admin.auth.admin.updateUserById).not.toHaveBeenCalled();
    expect(admin.rpc).not.toHaveBeenCalled();
  });

  it('الطالب المؤقت: اسم الدخول = رقم الهوية، وكلمة بداية، ورفع الإيقاف، ثم القاعدة', async () => {
    const { admin, client } = fake();
    const out = await completePendingIdentity(client, DOMAIN, 'actor', PERSON, '400123456');
    const arg = admin.auth.admin.updateUserById.mock.calls[0]![1];
    expect(arg.email).toBe('400123456@users.sufraa.org');
    expect(arg.ban_duration).toBe('none');
    expect(arg.password).toBeTruthy();
    expect(admin.rpc).toHaveBeenCalledWith('admin_complete_student_identity', { p_actor: 'actor', p_person: PERSON, p_username: '400123456' });
    expect(out).toEqual({ username: '400123456', temporary_password: arg.password });
  });

  it('فشل القاعدة: يعود الحساب موقوفاً ببريده القديم', async () => {
    const { admin, client } = fake();
    admin.rpc.mockResolvedValue({ data: null, error: { code: 'P0001', message: 'forbidden', details: '{}' } });
    await expect(completePendingIdentity(client, DOMAIN, 'actor', PERSON, '400123456')).rejects.toBeInstanceOf(AppError);
    const revert = admin.auth.admin.updateUserById.mock.calls[1]![1];
    expect(revert).toEqual({ email: 'tmp.0001@users.sufraa.org', email_confirm: true, ban_duration: '876000h' });
  });

  it('اسم الدخول (رقم الهوية) لحساب آخر: تعارض قبل لمس Auth', async () => {
    const { admin, client } = fake({ taken: true });
    await expect(completePendingIdentity(client, DOMAIN, 'actor', PERSON, '400123456')).rejects.toMatchObject({ code: 'conflict' });
    expect(admin.auth.admin.updateUserById).not.toHaveBeenCalled();
  });
});
