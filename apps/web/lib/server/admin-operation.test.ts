import { describe, expect, it, vi, type Mock } from 'vitest';
import { AppError } from '@/lib/errors';
import { runAdminOperation, type AdminDeps, type OperationRequest } from './admin-operation';

const req: OperationRequest = {
  token: 'tok',
  operation: 'users.create',
  centerId: 'c1',
  payload: { kind: 'staff' },
  idempotencyKey: '10000000-0000-4000-8000-000000000001',
};

type MockedDeps = { [K in keyof AdminDeps]: Mock<AdminDeps[K]> };

function makeDeps(over: Partial<AdminDeps> = {}): MockedDeps {
  const deps = {
    getUser: vi.fn().mockResolvedValue({ id: 'actor-1' }),
    authorize: vi.fn().mockResolvedValue({ status: 'authorized', intent_id: 'intent-1' }),
    claim: vi.fn().mockResolvedValue({ claimed: true }),
    finish: vi.fn().mockResolvedValue(undefined),
    fail: vi.fn().mockResolvedValue(undefined),
    ...over,
  };
  return deps as unknown as MockedDeps;
}

describe('runAdminOperation', () => {
  it('المسار السليم: هوية ثم تفويض ثم حجز ثم تنفيذ، بالترتيب', async () => {
    const deps = makeDeps();
    const calls: string[] = [];
    deps.getUser.mockImplementation(async () => (calls.push('getUser'), { id: 'actor-1' }));
    deps.authorize.mockImplementation(async () => (calls.push('authorize'), { status: 'authorized', intent_id: 'intent-1' }));
    deps.claim.mockImplementation(async () => (calls.push('claim'), { claimed: true }));
    const out = await runAdminOperation(deps, req, async () => (calls.push('execute'), { response: { ok: 1 } }));
    expect(calls).toEqual(['getUser', 'authorize', 'claim', 'execute']);
    expect(out).toEqual({ replay: false, data: { ok: 1 } });
    expect(deps.claim).toHaveBeenCalledWith('intent-1', 'actor-1', req.payload);
  });

  it('توكن غير صالح: 401 ولا شيء بعده', async () => {
    const deps = makeDeps({ getUser: vi.fn().mockResolvedValue(null) });
    const execute = vi.fn();
    await expect(runAdminOperation(deps, req, execute)).rejects.toMatchObject({ code: 'unauthenticated' });
    expect(deps.authorize).not.toHaveBeenCalled();
    expect(execute).not.toHaveBeenCalled();
  });

  it('رفض التفويض: لا حجز ولا تنفيذ', async () => {
    const deps = makeDeps({ authorize: vi.fn().mockRejectedValue(new AppError('forbidden')) });
    const execute = vi.fn();
    await expect(runAdminOperation(deps, req, execute)).rejects.toMatchObject({ code: 'forbidden' });
    expect(deps.claim).not.toHaveBeenCalled();
    expect(execute).not.toHaveBeenCalled();
  });

  it('نفس المفتاح نُفذ سابقاً: يرجع النتيجة المخزنة دون حجز أو تنفيذ', async () => {
    const deps = makeDeps({
      authorize: vi.fn().mockResolvedValue({ status: 'succeeded', intent_id: 'intent-1', result: { user_id: 'u1' } }),
    });
    const execute = vi.fn();
    const out = await runAdminOperation(deps, req, execute);
    expect(out).toEqual({ replay: true, data: { user_id: 'u1' } });
    expect(deps.claim).not.toHaveBeenCalled();
    expect(execute).not.toHaveBeenCalled();
  });

  it.each([
    ['forbidden', 'forbidden'],
    ['expired', 'invalid_state'],
    ['mismatch', 'invalid_state'],
    ['already_executing', 'in_progress'],
    ['already_succeeded', 'duplicate'],
    ['سبب_غير_معروف', 'invalid_state'],
  ])('فشل الحجز (%s) يصبح %s ولا ينفَّذ شيء', async (reason, code) => {
    const deps = makeDeps({ claim: vi.fn().mockResolvedValue({ claimed: false, reason }) });
    const execute = vi.fn();
    await expect(runAdminOperation(deps, req, execute)).rejects.toMatchObject({ code });
    expect(execute).not.toHaveBeenCalled();
    expect(deps.fail).not.toHaveBeenCalled(); // الحجز الفاشل ختمته القاعدة نفسها
  });

  it('فشل التنفيذ: تُختم النية failed ويُرفع الخطأ', async () => {
    const deps = makeDeps();
    await expect(
      runAdminOperation(deps, req, async () => {
        throw new Error('boom');
      }),
    ).rejects.toMatchObject({ code: 'internal' });
    expect(deps.fail).toHaveBeenCalledWith('intent-1', { stage: 'execute', message: 'boom' });
  });

  it('AppError من التنفيذ يُحفظ رمزه', async () => {
    const deps = makeDeps();
    await expect(
      runAdminOperation(deps, req, async () => {
        throw new AppError('conflict', { field: 'username' });
      }),
    ).rejects.toMatchObject({ code: 'conflict' });
    expect(deps.fail).toHaveBeenCalledTimes(1);
  });

  it('فشل ختم failed لا يخفي الخطأ الأصلي', async () => {
    const deps = makeDeps({ fail: vi.fn().mockRejectedValue(new Error('db down')) });
    await expect(
      runAdminOperation(deps, req, async () => {
        throw new AppError('conflict');
      }),
    ).rejects.toMatchObject({ code: 'conflict' });
  });

  it('ctx.finish يمرر معرف النية', async () => {
    const deps = makeDeps();
    await runAdminOperation(deps, req, async (ctx) => {
      await ctx.finish({ done: true });
      return { response: {} };
    });
    expect(deps.finish).toHaveBeenCalledWith('intent-1', { done: true });
  });
});
