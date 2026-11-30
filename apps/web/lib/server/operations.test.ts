import { describe, expect, it, vi } from 'vitest';
import { AppError } from '@/lib/errors';
import type { OperationContext } from './admin-operation';
import type { AdminClient } from './admin-client';
import {
  buildAuthIdentity,
  executeChangeUsername,
  executeCreateUser,
  executeDisableUser,
  executeResetMfa,
  executeResetPassword,
  type Services,
} from './operations';

const DOMAIN = 'sufraa.org';
const USER = '20000000-0000-4000-8000-000000000001';

function fake() {
  const admin = {
    auth: {
      admin: {
        createUser: vi.fn(),
        updateUserById: vi.fn().mockResolvedValue({ error: null }),
        deleteUser: vi.fn().mockResolvedValue({ error: null }),
        listUsers: vi.fn().mockResolvedValue({ data: { users: [] }, error: null }),
        getUserById: vi.fn(),
        mfa: { listFactors: vi.fn(), deleteFactor: vi.fn().mockResolvedValue({ error: null }) },
      },
    },
    rpc: vi.fn().mockResolvedValue({ data: {}, error: null }),
    // استعلام توفر اسم المستخدم: from('profiles').select().eq().neq().limit()
    from: vi.fn(),
    taken: vi.fn().mockResolvedValue({ data: [], error: null }),
  };
  const query = { select: () => query, eq: () => query, neq: () => query, limit: () => admin.taken() };
  admin.from.mockReturnValue(query);
  const services: Services = { admin: admin as unknown as AdminClient, academyDomain: DOMAIN };
  return { admin, services };
}

function ctx(payload: Record<string, unknown>, finish = vi.fn().mockResolvedValue(undefined)): OperationContext {
  return { intentId: 'intent-1', actorId: 'actor-1', centerId: 'c1', payload, idempotencyKey: 'key-1', finish };
}

describe('buildAuthIdentity', () => {
  it('الطالب: بريد اصطناعي من اسم المستخدم', () =>
    expect(buildAuthIdentity({ kind: 'student', username: 'ahmad.k23' }, DOMAIN)).toEqual({
      email: 'ahmad.k23@users.sufraa.org',
    }));
  it('ولي الأمر: بريد اصطناعي مشتق من الجوال', () =>
    expect(buildAuthIdentity({ kind: 'guardian', phone: '+201012345678' }, DOMAIN)).toEqual({
      email: 'tel.201012345678@users.sufraa.org',
    }));
  it('الموظف: بريده الحقيقي إن وُجد', () =>
    expect(buildAuthIdentity({ kind: 'staff', email: 'a@b.org', username: 'x.y.z1' }, DOMAIN)).toEqual({ email: 'a@b.org' }));
  it('الموظف بلا بريد: اصطناعي', () =>
    expect(buildAuthIdentity({ kind: 'staff', username: 'teacher.a' }, DOMAIN)).toEqual({
      email: 'teacher.a@users.sufraa.org',
    }));
});

describe('executeCreateUser', () => {
  it('ينشئ حساب Auth ثم يكمل النية، ويعيد كلمة مؤقتة مطابقة لما أُرسل لـ Auth', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    const out = await executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' }));

    const arg = admin.auth.admin.createUser.mock.calls[0]![0];
    expect(arg.email).toBe('ahmad.k23@users.sufraa.org');
    expect(arg.email_confirm).toBe(true);
    expect(arg.app_metadata).toEqual({ idempotency_key: 'key-1', intent_id: 'intent-1' });
    expect(arg.password).toHaveLength(12);
    expect(admin.rpc).toHaveBeenCalledWith('admin_apply_user_create', { p_intent: 'intent-1', p_user_id: USER });
    expect(out.response).toEqual({ user_id: USER, temporary_password: arg.password, must_change_password: true });
  });

  it('D228: الطالب المؤقت من التقرير: حساب موقوف، ولا كلمة مرور تُعرض', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    admin.rpc.mockResolvedValue({ data: { user_id: USER, student_id: 'st-1' }, error: null });
    const out = await executeCreateUser(services, ctx({ kind: 'student', full_name: 'محمود هيثم جرادة', username: 'tmp.0001', pending_identity: true, circle_id: 'c', start_date: '2026-11-01' }));
    const arg = admin.auth.admin.createUser.mock.calls[0]![0];
    expect(arg.email).toBe('tmp.0001@users.sufraa.org');
    expect(arg.ban_duration).toBe('876000h');
    expect(out.response).toEqual({ user_id: USER, student_id: 'st-1', pending_identity: true });
  });

  it('والطالب العادي بلا إيقاف', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    await executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' }));
    expect(admin.auth.admin.createUser.mock.calls[0]![0].ban_duration).toBeUndefined();
  });

  it('ولي الأمر يُنشأ ببريد اصطناعي من جوّاله ولا يُرسل الجوال لـ Auth', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    await executeCreateUser(services, ctx({ kind: 'guardian', full_name: 'والد', phone: '+201012345678' }));
    const arg = admin.auth.admin.createUser.mock.calls[0]![0];
    expect(arg.email).toBe('tel.201012345678@users.sufraa.org');
    expect(arg.email_confirm).toBe(true);
    expect(arg.phone).toBeUndefined();
  });

  it('فشل إكمال النية بعد إنشاء Auth: يحذف مستخدم Auth ولا يتركه يتيماً', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    admin.rpc.mockResolvedValue({ data: null, error: { code: 'P0001', message: 'invalid_state', details: '{}' } });
    await expect(
      executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' })),
    ).rejects.toMatchObject({ code: 'invalid_state' });
    expect(admin.auth.admin.deleteUser).toHaveBeenCalledWith(USER);
  });

  it('تكرار اسم المستخدم في profiles (23505) يظهر conflict ويُحذف مستخدم Auth', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    admin.rpc.mockResolvedValue({ data: null, error: { code: '23505', message: 'duplicate key' } });
    await expect(
      executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' })),
    ).rejects.toMatchObject({ code: 'conflict' });
    expect(admin.auth.admin.deleteUser).toHaveBeenCalledWith(USER);
  });

  it('حساب Auth موجود لنفس المفتاح (انقطاع سابق): يعيد استخدامه بكلمة جديدة', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: null }, error: { code: 'email_exists', message: 'x' } });
    admin.auth.admin.listUsers.mockResolvedValue({
      data: { users: [{ id: 'other', app_metadata: {} }, { id: USER, app_metadata: { idempotency_key: 'key-1' } }] },
      error: null,
    });
    const out = await executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' }));
    const sent = admin.auth.admin.createUser.mock.calls[0]![0].password;
    expect(admin.auth.admin.updateUserById).toHaveBeenCalledWith(USER, { password: sent });
    expect(admin.rpc).toHaveBeenCalledWith('admin_apply_user_create', { p_intent: 'intent-1', p_user_id: USER });
    expect(out.response.user_id).toBe(USER);
  });

  it('الحساب موجود لمفتاح آخر: conflict دون إكمال أو حذف', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: null }, error: { code: 'email_exists', message: 'x' } });
    admin.auth.admin.listUsers.mockResolvedValue({
      data: { users: [{ id: 'someone', app_metadata: { idempotency_key: 'other-key' } }] },
      error: null,
    });
    await expect(
      executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' })),
    ).rejects.toMatchObject({ code: 'conflict' });
    expect(admin.rpc).not.toHaveBeenCalled();
    expect(admin.auth.admin.deleteUser).not.toHaveBeenCalled();
  });

  it('خطأ Auth آخر: internal ولا إكمال', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: null }, error: { code: 'unexpected', message: 'boom' } });
    await expect(
      executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' })),
    ).rejects.toMatchObject({ code: 'internal' });
    expect(admin.rpc).not.toHaveBeenCalled();
  });
});

describe('executeDisableUser', () => {
  it('يحظر في Auth ثم يكمل النية ثم يلغي الجلسات، بالترتيب', async () => {
    const { admin, services } = fake();
    const order: string[] = [];
    admin.auth.admin.updateUserById.mockImplementation(async () => (order.push('ban'), { error: null }));
    admin.rpc.mockImplementation(async (fn: string) => (order.push(fn), { data: 0, error: null }));
    const finish = vi.fn().mockImplementation(async () => void order.push('finish'));
    await executeDisableUser(services, ctx({ user_id: USER }, finish));
    expect(order).toEqual(['ban', 'finish', 'admin_revoke_sessions']);
    expect(admin.auth.admin.updateUserById).toHaveBeenCalledWith(USER, { ban_duration: '876000h' });
  });

  it('فشل الحظر: لا إكمال للنية', async () => {
    const { admin, services } = fake();
    admin.auth.admin.updateUserById.mockResolvedValue({ error: { message: 'x' } });
    const finish = vi.fn();
    await expect(executeDisableUser(services, ctx({ user_id: USER }, finish))).rejects.toMatchObject({ code: 'internal' });
    expect(finish).not.toHaveBeenCalled();
  });
});

describe('executeResetPassword', () => {
  it('يضبط كلمة مؤقتة ويكمل ويلغي الجلسات ويعيد الكلمة', async () => {
    const { admin, services } = fake();
    const finish = vi.fn().mockResolvedValue(undefined);
    const out = await executeResetPassword(services, ctx({ user_id: USER }, finish));
    const { password } = admin.auth.admin.updateUserById.mock.calls[0]![1];
    expect(out.response).toEqual({ user_id: USER, temporary_password: password, must_change_password: true });
    expect(finish).toHaveBeenCalledOnce();
    expect(admin.rpc).toHaveBeenCalledWith('admin_revoke_sessions', { p_user: USER });
  });

  it('فشل Auth: لا إكمال ولا كلمة تُعاد', async () => {
    const { admin, services } = fake();
    admin.auth.admin.updateUserById.mockResolvedValue({ error: { message: 'x' } });
    const finish = vi.fn();
    await expect(executeResetPassword(services, ctx({ user_id: USER }, finish))).rejects.toMatchObject({ code: 'internal' });
    expect(finish).not.toHaveBeenCalled();
  });

  it('معرف مستهدف مفقود: validation_failed', async () => {
    const { services } = fake();
    await expect(executeResetPassword(services, ctx({}))).rejects.toMatchObject({ code: 'validation_failed' });
  });
});

describe('executeChangeUsername', () => {
  it('حساب بريده اصطناعي: يتبع البريد الاسم الجديد', async () => {
    const { admin, services } = fake();
    admin.auth.admin.getUserById.mockResolvedValue({ data: { user: { email: 'old.name@users.sufraa.org' } }, error: null });
    await executeChangeUsername(services, ctx({ user_id: USER, username: 'new.name' }));
    expect(admin.auth.admin.updateUserById).toHaveBeenCalledWith(USER, {
      email: 'new.name@users.sufraa.org',
      email_confirm: true,
    });
  });

  it('حساب ببريد حقيقي: يتغير الاسم في الـ profile فقط', async () => {
    const { admin, services } = fake();
    const finish = vi.fn().mockResolvedValue(undefined);
    admin.auth.admin.getUserById.mockResolvedValue({ data: { user: { email: 'real@example.org' } }, error: null });
    await executeChangeUsername(services, ctx({ user_id: USER, username: 'new.name' }, finish));
    expect(admin.auth.admin.updateUserById).not.toHaveBeenCalled();
    expect(finish).toHaveBeenCalledWith({ user_id: USER, username: 'new.name' });
  });

  it('الاسم محجوز لحساب آخر: conflict', async () => {
    const { admin, services } = fake();
    admin.auth.admin.getUserById.mockResolvedValue({ data: { user: { email: 'old@users.sufraa.org' } }, error: null });
    admin.auth.admin.updateUserById.mockResolvedValue({ error: { code: 'email_exists', message: 'x' } });
    const finish = vi.fn();
    await expect(
      executeChangeUsername(services, ctx({ user_id: USER, username: 'taken.name' }, finish)),
    ).rejects.toMatchObject({ code: 'conflict' });
    expect(finish).not.toHaveBeenCalled();
  });

  it('الاسم محجوز في profiles: conflict قبل لمس Auth', async () => {
    const { admin, services } = fake();
    admin.auth.admin.getUserById.mockResolvedValue({ data: { user: { email: 'old.name@users.sufraa.org' } }, error: null });
    admin.taken.mockResolvedValue({ data: [{ id: 'other' }], error: null });
    const finish = vi.fn();
    await expect(executeChangeUsername(services, ctx({ user_id: USER, username: 'taken.name' }, finish))).rejects.toMatchObject({
      code: 'conflict',
      details: { field: 'username' },
    });
    expect(admin.from).toHaveBeenCalledWith('profiles');
    expect(admin.auth.admin.updateUserById).not.toHaveBeenCalled();
    expect(finish).not.toHaveBeenCalled();
  });

  it('فشل الإكمال بعد تغيير بريد Auth (سباق على الاسم): يُعاد البريد القديم ويظهر الخطأ', async () => {
    const { admin, services } = fake();
    admin.auth.admin.getUserById.mockResolvedValue({ data: { user: { email: 'old.name@users.sufraa.org' } }, error: null });
    const finish = vi.fn().mockRejectedValue(new AppError('conflict', { field: 'username' }));
    await expect(executeChangeUsername(services, ctx({ user_id: USER, username: 'new.name' }, finish))).rejects.toMatchObject({
      code: 'conflict',
    });
    expect(admin.auth.admin.updateUserById).toHaveBeenNthCalledWith(1, USER, { email: 'new.name@users.sufraa.org', email_confirm: true });
    expect(admin.auth.admin.updateUserById).toHaveBeenNthCalledWith(2, USER, { email: 'old.name@users.sufraa.org', email_confirm: true });
  });

  it('فشل الإكمال لحساب ببريد حقيقي: لا يُمس Auth', async () => {
    const { admin, services } = fake();
    admin.auth.admin.getUserById.mockResolvedValue({ data: { user: { email: 'real@example.org' } }, error: null });
    const finish = vi.fn().mockRejectedValue(new AppError('conflict', { field: 'username' }));
    await expect(executeChangeUsername(services, ctx({ user_id: USER, username: 'new.name' }, finish))).rejects.toMatchObject({
      code: 'conflict',
    });
    expect(admin.auth.admin.updateUserById).not.toHaveBeenCalled();
  });

  it('تعذّر إرجاع البريد: internal بمرحلة واضحة (للمصالحة)', async () => {
    const { admin, services } = fake();
    admin.auth.admin.getUserById.mockResolvedValue({ data: { user: { email: 'old.name@users.sufraa.org' } }, error: null });
    admin.auth.admin.updateUserById.mockResolvedValueOnce({ error: null }).mockResolvedValueOnce({ error: { message: 'down' } });
    const finish = vi.fn().mockRejectedValue(new AppError('conflict', { field: 'username' }));
    const spy = vi.spyOn(console, 'error').mockImplementation(() => {});
    await expect(executeChangeUsername(services, ctx({ user_id: USER, username: 'new.name' }, finish))).rejects.toMatchObject({
      code: 'internal',
      details: { stage: 'auth_email_revert' },
    });
    spy.mockRestore();
  });
});

describe('executeResetMfa', () => {
  it('يحذف كل العوامل ثم يكمل', async () => {
    const { admin, services } = fake();
    admin.auth.admin.mfa.listFactors.mockResolvedValue({ data: { factors: [{ id: 'f1' }, { id: 'f2' }] }, error: null });
    const finish = vi.fn().mockResolvedValue(undefined);
    const out = await executeResetMfa(services, ctx({ user_id: USER }, finish));
    expect(admin.auth.admin.mfa.deleteFactor).toHaveBeenCalledWith({ id: 'f1', userId: USER });
    expect(admin.auth.admin.mfa.deleteFactor).toHaveBeenCalledWith({ id: 'f2', userId: USER });
    expect(out.response.factors_removed).toBe(2);
    expect(finish).toHaveBeenCalledOnce();
  });
});

describe('executeCreateUser: الطالب وولي الأمر', () => {
  it('يعيد student_id من إكمال النية عند إنشاء طالب', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    admin.rpc.mockResolvedValue({ data: { user_id: USER, student_id: '51000000-0000-4000-8000-000000000001' }, error: null });
    const out = await executeCreateUser(services, ctx({ kind: 'student', full_name: 'أحمد', username: 'ahmad.k23' }));
    expect(out.response.student_id).toBe('51000000-0000-4000-8000-000000000001');
  });

  it('لا يضيف student_id لغير الطلاب', async () => {
    const { admin, services } = fake();
    admin.auth.admin.createUser.mockResolvedValue({ data: { user: { id: USER } }, error: null });
    admin.rpc.mockResolvedValue({ data: { user_id: USER, student_id: null }, error: null });
    const out = await executeCreateUser(services, ctx({ kind: 'staff', full_name: 'معلم', username: 'teacher.a' }));
    expect(out.response).not.toHaveProperty('student_id');
  });
});
