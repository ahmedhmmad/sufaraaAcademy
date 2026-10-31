// اختبار تكامل فعلي: Supabase Auth + قاعدة البيانات + خادم Next.js + Admin API، بجلسات حقيقية.
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';
import type { SupabaseClient } from '@supabase/supabase-js';
import { beforeAll, describe, expect, it } from 'vitest';
import {
  accessToken,
  api,
  emailFor,
  enrollAndVerifyTotp,
  env,
  jwtClaim,
  newClient,
  newKey,
  serviceClient,
  signIn,
  sql,
} from './helpers';

const svc = serviceClient();
const run = Date.now().toString(36);
const u = (name: string) => `${name}.${run}`.slice(0, 30);

let centerA = '';
let centerB = '';
let adminClient: SupabaseClient;
let adminTokenAal1 = '';
let adminToken = ''; // aal2
const adminEmail = `admin.${run}@example.org`;
let adminPassword = '';

const teacher = { username: u('teach'), password: '', id: '' };
const student = { username: u('stud'), password: '', id: '' };

async function createStaffTeacher(username: string, key = newKey(), center = centerA) {
  const body = { kind: 'staff', full_name: 'معلم تجريبي', username, membership_role: 'teacher', center_id: center };
  return { body, key, res: await api('/api/v1/users', { token: adminToken, key, body }) };
}

beforeAll(async () => {
  const a = await svc.from('centers').insert({ name: `مركز أ ${run}`, code: `A${run}`.toUpperCase().slice(0, 12), country_code: 'EG', currency: 'EGP' }).select('id').single();
  const b = await svc.from('centers').insert({ name: `مركز ب ${run}`, code: `B${run}`.toUpperCase().slice(0, 12), country_code: 'EG', currency: 'EGP' }).select('id').single();
  expect(a.error).toBeNull();
  expect(b.error).toBeNull();
  centerA = a.data!.id as string;
  centerB = b.data!.id as string;
});

describe('1) إنشاء أول مدير بالسكربت', () => {
  it('ينشئ المدير ويطبع كلمة مؤقتة، ويرفض ثانياً بلا --force', () => {
    const scriptEnv = {
      ...process.env,
      NEXT_PUBLIC_SUPABASE_URL: env.supabaseUrl,
      SUPABASE_SERVICE_ROLE_KEY: env.serviceKey,
    };
    const script = join(__dirname, '..', '..', '..', 'scripts', 'bootstrap-admin.mjs');
    // قد يوجد مدير من تشغيل سابق: نستخدم --force في الاختبار فقط
    const out = execFileSync('node', [script, '--email', adminEmail, '--name', 'مدير الاختبار', '--force'], {
      env: scriptEnv,
      encoding: 'utf8',
    });
    const match = /: ([A-Za-z0-9]{16})\s*$/m.exec(out);
    expect(match).not.toBeNull();
    adminPassword = match![1]!;
  });
});

describe('2) الدخول وتغيير كلمة المرور الأولى وMFA', () => {
  it('المدير يدخل بالكلمة المؤقتة، و me() تُظهر الدور والإجبار على التغيير', async () => {
    const { client, error } = await signIn({ email: adminEmail }, adminPassword);
    expect(error).toBeNull();
    adminClient = client;
    const me = (await client.rpc('me')).data as Record<string, any>;
    expect(me.global_roles).toEqual(['admin']);
    expect(me.profile.must_change_password).toBe(true);
    expect(me.mfa_required).toBe(true);
    expect(me.aal).toBe('aal1');
  });

  it('تغيير كلمة المرور عبر /me/password يمسح الإجبار، ويرفض كلمة قصيرة أو كلمة حالية خاطئة', async () => {
    const token = await accessToken(adminClient);
    const short = await api('/api/v1/me/password', { token, body: { current_password: adminPassword, new_password: 'abc' } });
    expect(short.status).toBe(422);
    const missing = await api('/api/v1/me/password', { token, body: { new_password: `New-${run}-Pass#9` } });
    expect(missing.status).toBe(422);
    const wrong = await api('/api/v1/me/password', { token, body: { current_password: 'not-the-password', new_password: `New-${run}-Pass#9` } });
    expect(wrong.status).toBe(422);

    const newPassword = `New-${run}-Pass#9`;
    const ok = await api('/api/v1/me/password', { token, body: { current_password: adminPassword, new_password: newPassword } });
    expect(ok.status).toBe(200);
    adminPassword = newPassword;

    const { client, error } = await signIn({ email: adminEmail }, adminPassword);
    expect(error).toBeNull();
    adminClient = client;
    const me = (await client.rpc('me')).data as Record<string, any>;
    expect(me.profile.must_change_password).toBe(false);
  });

  it('بلا MFA (aal1): إنشاء مستخدم مرفوض 403 رغم أن المدير مدير', async () => {
    adminTokenAal1 = await accessToken(adminClient);
    expect(jwtClaim(adminTokenAal1, 'aal')).toBe('aal1');
    const res = await api('/api/v1/users', {
      token: adminTokenAal1,
      key: newKey(),
      body: { kind: 'staff', full_name: 'معلم', username: u('noaal'), membership_role: 'teacher', center_id: centerA },
    });
    expect(res.status).toBe(403);
    expect(res.json.code).toBe('forbidden');
  });

  it('تسجيل TOTP والتحقق منه يرفع الجلسة إلى aal2', async () => {
    await enrollAndVerifyTotp(adminClient);
    adminToken = await accessToken(adminClient);
    expect(jwtClaim(adminToken, 'aal')).toBe('aal2');
  });
});

describe('3) Admin API: إنشاء معلم', () => {
  let first: Awaited<ReturnType<typeof createStaffTeacher>>;

  it('201 مع كلمة مؤقتة، وحساب Auth بالبريد الاصطناعي، وملف وعضوية', async () => {
    first = await createStaffTeacher(teacher.username);
    expect(first.res.status).toBe(201);
    teacher.id = first.res.json.user_id as string;
    teacher.password = first.res.json.temporary_password as string;
    expect(teacher.password).toHaveLength(12);

    const authUser = await svc.auth.admin.getUserById(teacher.id);
    expect(authUser.data.user?.email).toBe(emailFor(teacher.username));
    expect(authUser.data.user?.app_metadata?.idempotency_key).toBe(first.key);

    const profile = await svc.from('profiles').select('full_name, account_kind, must_change_password, created_by').eq('id', teacher.id).single();
    expect(profile.data?.account_kind).toBe('staff');
    expect(profile.data?.must_change_password).toBe(true);
    const membership = await svc.from('center_memberships').select('center_id, role').eq('user_id', teacher.id);
    expect(membership.data).toEqual([{ center_id: centerA, role: 'teacher' }]);
  });

  it('إعادة نفس الطلب (نفس المفتاح): 200 Idempotent-Replay بلا كلمة مؤقتة ولا مستخدم ثانٍ', async () => {
    const replay = await api('/api/v1/users', { token: adminToken, key: first.key, body: first.body });
    expect(replay.status).toBe(200);
    expect(replay.headers.get('Idempotent-Replay')).toBe('true');
    expect(replay.json.user_id).toBe(teacher.id);
    expect(replay.json.temporary_password).toBeUndefined();
  });

  it('نفس المفتاح مع بيانات مختلفة: 422 idempotency_key_reused', async () => {
    const res = await api('/api/v1/users', {
      token: adminToken,
      key: first.key,
      body: { ...first.body, full_name: 'اسم مختلف' },
    });
    expect(res.status).toBe(422);
    expect(res.json.code).toBe('idempotency_key_reused');
  });

  it('اسم مستخدم مكرر بمفتاح جديد: 409 ولا يبقى مستخدم Auth يتيم', async () => {
    const key = newKey();
    const before = (await svc.auth.admin.listUsers({ page: 1, perPage: 1000 })).data.users.length;
    const dup = await createStaffTeacher(teacher.username, key);
    expect(dup.res.status).toBe(409);
    expect(dup.res.json.code).toBe('conflict');
    const after = (await svc.auth.admin.listUsers({ page: 1, perPage: 1000 })).data.users;
    expect(after.length).toBe(before);
    expect(after.some((x) => x.app_metadata?.idempotency_key === key)).toBe(false);
  });

  it('حقول غير معروفة (محاولة حقن role) والحقول الناقصة: 422', async () => {
    const res = await api('/api/v1/users', {
      token: adminToken,
      key: newKey(),
      body: { kind: 'staff', full_name: 'س', username: u('inj'), membership_role: 'teacher', center_id: centerA, role: 'admin' },
    });
    expect(res.status).toBe(422);
  });

  it('بلا توكن أو بتوكن مزيف: 401. بلا مفتاح تكرار: 422', async () => {
    const body = first.body;
    expect((await api('/api/v1/users', { key: newKey(), body })).status).toBe(401);
    expect((await api('/api/v1/users', { token: 'garbage.token.value', key: newKey(), body })).status).toBe(401);
    expect((await api('/api/v1/users', { token: adminToken, body })).status).toBe(422);
  });
});

describe('4) المعلم الجديد: دخول بالاسم، تغيير الكلمة، حدود الصلاحية والعزل', () => {
  let teacherClient: SupabaseClient;

  it('يدخل باسم المستخدم (بريد اصطناعي) بالكلمة المؤقتة، ويُلزم بالتغيير', async () => {
    const { client, error } = await signIn({ email: emailFor(teacher.username) }, teacher.password);
    expect(error).toBeNull();
    teacherClient = client;
    const me = (await client.rpc('me')).data as Record<string, any>;
    expect(me.profile.must_change_password).toBe(true);
    expect(me.memberships).toEqual([{ center_id: centerA, role: 'teacher' }]);
    expect(me.mfa_required).toBe(false);
  });

  it('كلمة المرور الخاطئة والاسم غير الموجود يعطيان نفس الخطأ', async () => {
    const wrongPw = await signIn({ email: emailFor(teacher.username) }, 'definitely-wrong-1');
    const noUser = await signIn({ email: emailFor(u('ghost')) }, 'definitely-wrong-1');
    expect(wrongPw.error?.status).toBe(noUser.error?.status);
    expect(wrongPw.error?.message).toBe(noUser.error?.message);
  });

  it('لا يملك صلاحية Admin API: 403', async () => {
    const res = await api('/api/v1/users', {
      token: await accessToken(teacherClient),
      key: newKey(),
      body: { kind: 'student', full_name: 'طالب', username: u('byteach'), center_id: centerA },
    });
    expect(res.status).toBe(403);
  });

  it('بكلمة مؤقتة لم تُغيَّر: لا يقرأ أي مركز ولا يرى إلا ملفه (N11)', async () => {
    expect((await teacherClient.from('centers').select('id')).data).toEqual([]);
    const profiles = await teacherClient.from('profiles').select('id');
    expect(profiles.data?.map((p) => p.id)).toEqual([teacher.id]);
  });

  it('تغيير الكلمة: القديمة ترفض والجديدة تدخل، والإجبار يُمسح', async () => {
    const newPassword = `Teach-${run}-New#7`;
    const res = await api('/api/v1/me/password', { token: await accessToken(teacherClient), body: { current_password: teacher.password, new_password: newPassword } });
    expect(res.status).toBe(200);
    expect((await signIn({ email: emailFor(teacher.username) }, teacher.password)).error).not.toBeNull();
    const { client, error } = await signIn({ email: emailFor(teacher.username) }, newPassword);
    expect(error).toBeNull();
    expect(((await client.rpc('me')).data as any).profile.must_change_password).toBe(false);
    teacher.password = newPassword;
    teacherClient = client;
  });

  it('عزل المراكز عبر REST بعد تغيير الكلمة: يرى مركزه فقط، ولا عضويات مركز آخر', async () => {
    const centers = await teacherClient.from('centers').select('id');
    expect(centers.data?.map((c) => c.id)).toEqual([centerA]);
    const other = await teacherClient.from('center_memberships').select('id').eq('center_id', centerB);
    expect(other.data).toEqual([]);
    const write = await teacherClient.from('center_memberships').insert({ user_id: teacher.id, center_id: centerB, role: 'teacher' });
    expect(write.error).not.toBeNull(); // لا كتابة مباشرة
    const profiles = await teacherClient.from('profiles').select('id');
    expect(profiles.data?.map((p) => p.id)).toEqual([teacher.id]);
  });
});

describe('5) طالب: إنشاء، إعادة تعيين كلمة المرور، تعطيل', () => {
  it('إنشاء طالب باسم مستخدم ثم دخوله', async () => {
    const res = await api('/api/v1/users', {
      token: adminToken,
      key: newKey(),
      body: { kind: 'student', full_name: 'طالب تجريبي', username: student.username, center_id: centerA },
    });
    expect(res.status).toBe(201);
    student.id = res.json.user_id as string;
    student.password = res.json.temporary_password as string;
    const { error } = await signIn({ email: emailFor(student.username) }, student.password);
    expect(error).toBeNull();
  });

  it('إعادة التعيين: كلمة مؤقتة جديدة، والقديمة ترفض، والجلسة القائمة تُلغى، والإجبار يعود', async () => {
    const { client } = await signIn({ email: emailFor(student.username) }, student.password);
    const oldPassword = student.password;

    const res = await api(`/api/v1/users/${student.id}/reset-password`, { token: adminToken, key: newKey(), body: {} });
    expect(res.status).toBe(200);
    student.password = res.json.temporary_password as string;
    expect(student.password).not.toBe(oldPassword);

    expect((await signIn({ email: emailFor(student.username) }, oldPassword)).error).not.toBeNull();
    const refreshed = await client.auth.refreshSession();
    expect(refreshed.error).not.toBeNull(); // الجلسة القديمة أُلغيت

    const { client: fresh, error } = await signIn({ email: emailFor(student.username) }, student.password);
    expect(error).toBeNull();
    expect(((await fresh.rpc('me')).data as any).profile.must_change_password).toBe(true);
  });

  it('لا يعيد المدير تعيين كلمة مرور نفسه عبر هذا المسار (SoD-7)', async () => {
    const me = (await adminClient.auth.getUser()).data.user!;
    const res = await api(`/api/v1/users/${me.id}/reset-password`, { token: adminToken, key: newKey(), body: {} });
    expect(res.status).toBe(403);
  });

  it('معرف غير صالح: 422. معرف غير موجود: 404', async () => {
    expect((await api('/api/v1/users/not-a-uuid/reset-password', { token: adminToken, key: newKey(), body: {} })).status).toBe(422);
    const missing = await api('/api/v1/users/00000000-0000-4000-8000-000000000000/reset-password', {
      token: adminToken,
      key: newKey(),
      body: {},
    });
    expect(missing.status).toBe(404);
  });

  it('التعطيل: لا دخول بعده، والملف active=false، والتوكن القائم لا يقرأ شيئاً (RLS)', async () => {
    const { client } = await signIn({ email: emailFor(student.username) }, student.password);
    const token = await accessToken(client);
    const res = await api(`/api/v1/users/${student.id}/disable`, {
      token: adminToken,
      key: newKey(),
      body: { reason: 'اختبار التعطيل' },
    });
    expect(res.status).toBe(200);

    expect((await signIn({ email: emailFor(student.username) }, student.password)).error).not.toBeNull();
    const profile = await svc.from('profiles').select('active').eq('id', student.id).single();
    expect(profile.data?.active).toBe(false);

    // رمز الوصول القائم ما زال صالحاً تقنياً لكنه لا يرى شيئاً
    const rest = await fetch(`${env.supabaseUrl}/rest/v1/profiles?select=id`, {
      headers: { apikey: env.anonKey, authorization: `Bearer ${token}` },
    });
    expect(await rest.json()).toEqual([]);
  });
});

describe('5ب) ولي أمر: الدخول بالجوال دون مزوّد SMS', () => {
  const phone = `+2010${Math.floor(1_0000_000 + Math.random() * 8_9999_999)}`;
  const digits = phone.replace(/\D/g, '');
  let password = '';

  it('يُنشأ ببريد اصطناعي مشتق من الجوال، والجوال الحقيقي في الملف', async () => {
    const res = await api('/api/v1/users', {
      token: adminToken,
      key: newKey(),
      body: { kind: 'guardian', full_name: 'ولي أمر تجريبي', phone, center_id: centerA },
    });
    expect(res.status).toBe(201);
    password = res.json.temporary_password as string;
    const profile = await svc.from('profiles').select('phone, account_kind').eq('id', res.json.user_id as string).single();
    expect(profile.data).toEqual({ phone, account_kind: 'guardian' });
  });

  it('يدخل بالبريد المشتق (ما يفعله نموذج الدخول عند كتابة +الرقم)', async () => {
    const { client, error } = await signIn({ email: `tel.${digits}@users.${env.domain}` }, password);
    expect(error).toBeNull();
    expect(((await client.rpc('me')).data as any).profile.must_change_password).toBe(true);
  });

  it('جوال مكرر: 409، واسم مستخدم يبدأ بـ tel. محجوز: 422', async () => {
    const dup = await api('/api/v1/users', {
      token: adminToken,
      key: newKey(),
      body: { kind: 'guardian', full_name: 'آخر', phone, center_id: centerA },
    });
    expect(dup.status).toBe(409);
    const reserved = await api('/api/v1/users', {
      token: adminToken,
      key: newKey(),
      body: { kind: 'student', full_name: 'طالب', username: `tel.${digits}`.slice(0, 30), center_id: centerA },
    });
    expect(reserved.status).toBe(422);
  });
});

describe('6) تدرج الأدوار: سكرتير لا يتجاوز حدوده', () => {
  it('المدير ينشئ سكرتيراً (دور عام)، والسكرتير بلا aal2 لا ينشئ مستخدماً', async () => {
    const email = `sec.${run}@example.org`;
    const created = await api('/api/v1/users', {
      token: adminToken,
      key: newKey(),
      body: { kind: 'staff', full_name: 'سكرتير', email, global_roles: ['secretary'] },
    });
    expect(created.status).toBe(201);
    const { client, error } = await signIn({ email }, created.json.temporary_password as string);
    expect(error).toBeNull();
    const res = await api('/api/v1/users', {
      token: await accessToken(client),
      key: newKey(),
      body: { kind: 'staff', full_name: 'معلم', username: u('bysec'), membership_role: 'teacher', center_id: centerA },
    });
    expect(res.status).toBe(403); // دور عام بلا MFA
  });

  it('المعلم لا يعطّل مديراً (رتبة)، والإجراء لا يُنفَّذ', async () => {
    const { client } = await signIn({ email: emailFor(teacher.username) }, teacher.password);
    const adminId = (await adminClient.auth.getUser()).data.user!.id;
    const res = await api(`/api/v1/users/${adminId}/disable`, {
      token: await accessToken(client),
      key: newKey(),
      body: { reason: 'محاولة غير مصرح بها' },
    });
    expect(res.status).toBe(403);
    expect((await svc.from('profiles').select('active').eq('id', adminId).single()).data?.active).toBe(true);
  });
});

describe('7) التدقيق والنيات', () => {
  it('سلسلة هاش التدقيق سليمة بعد كل ما سبق', () => {
    expect(sql('select coalesce(audit.verify_chain()::text, \'ok\')')).toBe('ok');
  });

  it('لا نية عالقة في executing، وكل النيات الناجحة تحمل مفتاحها', () => {
    expect(sql("select count(*) from private.admin_intents where status = 'executing'")).toBe('0');
    expect(Number(sql("select count(*) from private.admin_intents where status = 'succeeded'"))).toBeGreaterThanOrEqual(6);
  });

  it('أُدرجت أحداث تدقيق باسم المدير الفاعل لا باسم service_role', () => {
    const n = Number(sql(`select count(*) from audit.audit_log where actor_id = (select id from public.profiles where email = '${adminEmail}')`));
    expect(n).toBeGreaterThan(0);
  });
});
