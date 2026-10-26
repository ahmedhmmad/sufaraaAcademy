import { describe, expect, it, vi } from 'vitest';
import type { AdminClient } from './admin-client';
import type { AdminDeps } from './admin-operation';
import { handleAdminRoute, readBearerToken, readIdempotencyKey } from './route-helpers';
import { changeUsernameSpec, createUserBody, createUserSpec, disableUserSpec } from './specs';

const KEY = '30000000-0000-4000-8000-000000000001';
const USER = '20000000-0000-4000-8000-000000000001';

function post(body: unknown, headers: Record<string, string> = {}) {
  return new Request('http://localhost/api/v1/users', {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: 'Bearer tok', 'idempotency-key': KEY, ...headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

function deps(over: Partial<AdminDeps> = {}): AdminDeps {
  return {
    getUser: vi.fn().mockResolvedValue({ id: 'actor-1' }),
    authorize: vi.fn().mockResolvedValue({ status: 'authorized', intent_id: 'intent-1' }),
    claim: vi.fn().mockResolvedValue({ claimed: true }),
    finish: vi.fn().mockResolvedValue(undefined),
    fail: vi.fn().mockResolvedValue(undefined),
    ...over,
  };
}

function services() {
  const admin = {
    auth: { admin: { createUser: vi.fn().mockResolvedValue({ data: { user: { id: USER } }, error: null }) } },
    rpc: vi.fn().mockResolvedValue({ data: {}, error: null }),
  };
  return { admin, overrides: { services: { admin: admin as unknown as AdminClient, academyDomain: 'sufraa.org' } } };
}

const validStudent = { kind: 'student', full_name: 'أحمد علي', username: 'ahmad.k23', center_id: '40000000-0000-4000-8000-000000000001' };

describe('الترويسات', () => {
  it('Bearer مطلوب', () => {
    expect(() => readBearerToken(new Request('http://x', { headers: {} }))).toThrow();
    expect(readBearerToken(new Request('http://x', { headers: { authorization: 'bearer abc' } }))).toBe('abc');
  });
  it('Idempotency-Key يجب أن يكون uuid', () => {
    expect(() => readIdempotencyKey(new Request('http://x', { headers: { 'idempotency-key': 'abc' } }))).toThrow();
    expect(() => readIdempotencyKey(new Request('http://x'))).toThrow();
  });
});

describe('مخطط إنشاء مستخدم (strict)', () => {
  it('يرفض حقولاً غير معروفة (محاولة حقن role أو active)', () => {
    expect(createUserBody.safeParse({ ...validStudent, role: 'admin' }).success).toBe(false);
    expect(createUserBody.safeParse({ ...validStudent, active: true }).success).toBe(false);
  });
  it('يرفض أدواراً عامة غير معروفة وجوالاً غير E.164', () => {
    expect(createUserBody.safeParse({ ...validStudent, global_roles: ['root'] }).success).toBe(false);
    expect(createUserBody.safeParse({ kind: 'guardian', full_name: 'والد', phone: '0101234567' }).success).toBe(false);
  });
  it('يطبّع اسم المستخدم والبريد', () => {
    const r = createUserBody.parse({ kind: 'staff', full_name: 'معلم', username: 'Teacher.A', email: 'T@X.ORG' });
    expect(r.username).toBe('teacher.a');
    expect(r.email).toBe('t@x.org');
  });
  it('الحمولة لا تحوي center_id ولا مفاتيح فارغة', () => {
    const body = createUserBody.parse({ ...validStudent, gender: undefined });
    const payload = createUserSpec.payload(body, {});
    expect(payload).toEqual({ kind: 'student', full_name: 'أحمد علي', username: 'ahmad.k23' });
  });
});

describe('handleAdminRoute', () => {
  it('بلا توكن: 401 ولا تُستدعى أي اعتمادية', async () => {
    const d = deps();
    const res = await handleAdminRoute(post(validStudent, { authorization: '' }), {}, createUserSpec, { ...services().overrides, deps: d });
    expect(res.status).toBe(401);
    expect(d.getUser).not.toHaveBeenCalled();
  });

  it('بلا مفتاح تكرار: 422', async () => {
    const res = await handleAdminRoute(post(validStudent, { 'idempotency-key': '' }), {}, createUserSpec, {
      ...services().overrides,
      deps: deps(),
    });
    expect(res.status).toBe(422);
    expect((await res.json()).details.fields).toEqual(['Idempotency-Key']);
  });

  it('JSON فاسد أو حقل زائد: 422 ولا تفويض', async () => {
    const d = deps();
    const o = { ...services().overrides, deps: d };
    expect((await handleAdminRoute(post('{not json'), {}, createUserSpec, o)).status).toBe(422);
    expect((await handleAdminRoute(post({ ...validStudent, role: 'admin' }), {}, createUserSpec, o)).status).toBe(422);
    expect(d.authorize).not.toHaveBeenCalled();
  });

  it('معرف المسار غير uuid: 422', async () => {
    const d = deps();
    const res = await handleAdminRoute(post({ reason: 'سبب كافٍ' }), { id: 'not-a-uuid' }, disableUserSpec, {
      ...services().overrides,
      deps: d,
    });
    expect(res.status).toBe(422);
    expect(d.getUser).not.toHaveBeenCalled();
  });

  it('رفض التفويض يصل كما هو بـ 403 دون تنفيذ خارجي', async () => {
    const { AppError } = await import('@/lib/errors');
    const s = services();
    const res = await handleAdminRoute(post(validStudent), {}, createUserSpec, {
      ...s.overrides,
      deps: deps({ authorize: vi.fn().mockRejectedValue(new AppError('forbidden', { reason: 'forbidden:users.create_student' })) }),
    });
    expect(res.status).toBe(403);
    expect((await res.json()).code).toBe('forbidden');
    expect(s.admin.auth.admin.createUser).not.toHaveBeenCalled();
  });

  it('النجاح: 201 مع كلمة مؤقتة، ويُرسل نفس الحمولة للتفويض وللحجز', async () => {
    const s = services();
    const d = deps();
    const res = await handleAdminRoute(post(validStudent), {}, createUserSpec, { ...s.overrides, deps: d });
    expect(res.status).toBe(201);
    const json = await res.json();
    expect(json.user_id).toBe(USER);
    expect(json.temporary_password).toHaveLength(12);
    const authorizeArgs = vi.mocked(d.authorize).mock.calls[0]![1];
    const claimPayload = vi.mocked(d.claim).mock.calls[0]![2];
    expect(authorizeArgs.payload).toEqual(claimPayload);
    expect(authorizeArgs.centerId).toBe(validStudent.center_id);
    expect(authorizeArgs.idempotencyKey).toBe(KEY);
    expect(authorizeArgs.operation).toBe('users.create');
  });

  it('إعادة نفس الطلب بعد نجاحه: 200 مع ترويسة Idempotent-Replay ولا كلمة مؤقتة', async () => {
    const s = services();
    const res = await handleAdminRoute(post(validStudent), {}, createUserSpec, {
      ...s.overrides,
      deps: deps({ authorize: vi.fn().mockResolvedValue({ status: 'succeeded', intent_id: 'intent-1', result: { user_id: USER } }) }),
    });
    expect(res.status).toBe(200);
    expect(res.headers.get('Idempotent-Replay')).toBe('true');
    expect(await res.json()).toEqual({ user_id: USER });
    expect(s.admin.auth.admin.createUser).not.toHaveBeenCalled();
  });

  it('أخطاء غير متوقعة: 500 بلا تسريب', async () => {
    const spy = vi.spyOn(console, 'error').mockImplementation(() => {});
    const res = await handleAdminRoute(post(validStudent), {}, createUserSpec, {
      ...services().overrides,
      deps: deps({ getUser: vi.fn().mockRejectedValue(new Error('secret connection string')) }),
    });
    expect(res.status).toBe(500);
    expect(JSON.stringify(await res.json())).not.toContain('secret');
    spy.mockRestore();
  });
});

describe('حمولات المسارات ذات المعرف', () => {
  it('اسم المستخدم يُطبَّع، والمعرف من المسار لا من الجسم', () => {
    const body = changeUsernameSpec.bodySchema.parse({ username: 'New.Name' });
    expect(changeUsernameSpec.payload(body, { id: USER })).toEqual({ user_id: USER, username: 'new.name' });
  });
  it('الجسم لا يقبل user_id (يُحقن من المسار فقط)', () => {
    expect(disableUserSpec.bodySchema.safeParse({ reason: 'سبب كافٍ', user_id: USER }).success).toBe(false);
  });
});

describe('guardian_of في إنشاء ولي أمر', () => {
  const guardian = { kind: 'guardian', full_name: 'ولي أمر', phone: '+201012345678', center_id: '40000000-0000-4000-8000-000000000001' };
  it('يقبل معرّفات طلاب صالحة وحدّاً أقصى 10', () => {
    expect(createUserBody.safeParse({ ...guardian, guardian_of: ['51000000-0000-4000-8000-000000000001'] }).success).toBe(true);
    expect(createUserBody.safeParse({ ...guardian, guardian_of: Array(11).fill('51000000-0000-4000-8000-000000000001') }).success).toBe(false);
  });
  it('يرفض معرفاً غير uuid', () => {
    expect(createUserBody.safeParse({ ...guardian, guardian_of: ['not-a-uuid'] }).success).toBe(false);
  });
  it('تدخل في الحمولة المربوطة بالتفويض', () => {
    const body = createUserBody.parse({ ...guardian, guardian_of: ['51000000-0000-4000-8000-000000000001'] });
    expect(createUserSpec.payload(body, {}).guardian_of).toEqual(['51000000-0000-4000-8000-000000000001']);
  });
});
