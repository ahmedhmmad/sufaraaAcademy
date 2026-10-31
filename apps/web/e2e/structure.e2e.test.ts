// المرحلة 2: الهيكل الإداري بجلسات حقيقية: حلقات، طلاب، تسجيل، وعزل المراكز لكل دور.
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';
import type { SupabaseClient } from '@supabase/supabase-js';
import { beforeAll, describe, expect, it } from 'vitest';
import { accessToken, api, emailFor, enrollAndVerifyTotp, env, newKey, serviceClient, signIn } from './helpers';

const svc = serviceClient();
const run = Date.now().toString(36);
const u = (name: string) => `${name}.${run}`.slice(0, 30);

let centerA = '';
let centerB = '';
let admin: SupabaseClient;
let adminToken = '';

const ids = { circleA: '', circleB: '', studentA: '', studentB: '', studentAProfile: '', guardian: '', enrollment: '', version: 0 };
let supervisor: SupabaseClient;
let teacher: SupabaseClient;
let guardian: SupabaseClient;
let studentClient: SupabaseClient;

/** يدخل بكلمة مؤقتة ثم يغيّرها عبر /me/password ويعيد الدخول: الجاهزية لاستخدام الصلاحيات. */
async function ready(email: string, temp: string) {
  const first = await signIn({ email }, temp);
  expect(first.error).toBeNull();
  const newPassword = `Pw-${run}-Ready#7`;
  const res = await api('/api/v1/me/password', { token: await accessToken(first.client), body: { current_password: temp, new_password: newPassword } });
  expect(res.status).toBe(200);
  const second = await signIn({ email }, newPassword);
  expect(second.error).toBeNull();
  return second.client;
}

async function createUser(body: Record<string, unknown>) {
  const res = await api('/api/v1/users', { token: adminToken, key: newKey(), body });
  expect(res.status).toBe(201);
  return res.json as { user_id: string; temporary_password: string; student_id?: string };
}

beforeAll(async () => {
  const a = await svc.from('centers').insert({ name: `هيكل أ ${run}`, code: `SA${run}`.toUpperCase().slice(0, 12), country_code: 'EG', currency: 'EGP' }).select('id').single();
  const b = await svc.from('centers').insert({ name: `هيكل ب ${run}`, code: `SB${run}`.toUpperCase().slice(0, 12), country_code: 'EG', currency: 'EGP' }).select('id').single();
  expect(a.error).toBeNull();
  expect(b.error).toBeNull();
  centerA = a.data!.id as string;
  centerB = b.data!.id as string;

  const email = `admin.s.${run}@example.org`;
  const script = join(__dirname, '..', '..', '..', 'scripts', 'bootstrap-admin.mjs');
  const out = execFileSync('node', [script, '--email', email, '--name', 'مدير الهيكل', '--force'], {
    env: { ...process.env, NEXT_PUBLIC_SUPABASE_URL: env.supabaseUrl, SUPABASE_SERVICE_ROLE_KEY: env.serviceKey },
    encoding: 'utf8',
  });
  const temp = /: ([A-Za-z0-9]{16})\s*$/m.exec(out)![1]!;
  admin = await ready(email, temp);
  await enrollAndVerifyTotp(admin);
  adminToken = await accessToken(admin);
});

describe('8) الحلقات والطلاب وأولياء الأمور (مدير)', () => {
  it('ينشئ حلقتين بمركزين مختلفين عبر RPC', async () => {
    const a = await admin.rpc('upsert_circle', { p_center: centerA, p_name: 'حلقة أ', p_type: 'hifz', p_capacity: 2 });
    const b = await admin.rpc('upsert_circle', { p_center: centerB, p_name: 'حلقة ب', p_type: 'hifz' });
    expect(a.error).toBeNull();
    expect(b.error).toBeNull();
    ids.circleA = (a.data as { id: string }).id;
    ids.circleB = (b.data as { id: string }).id;
  });

  it('ينشئ طالباً في كل مركز، وولي أمر مرتبطاً بطالب أ في الطلب نفسه', async () => {
    const sa = await createUser({ kind: 'student', full_name: 'طالب أ', username: u('sa'), center_id: centerA });
    const sb = await createUser({ kind: 'student', full_name: 'طالب ب', username: u('sb'), center_id: centerB });
    ids.studentA = sa.student_id!;
    ids.studentAProfile = sa.user_id;
    ids.studentB = sb.student_id!;
    expect(ids.studentA).toBeTruthy();

    const phone = `+2011${Math.floor(1_0000_000 + Math.random() * 8_9999_999)}`;
    const g = await createUser({ kind: 'guardian', full_name: 'ولي أ', phone, center_id: centerA, guardian_of: [ids.studentA] });
    ids.guardian = g.user_id;
    const link = await svc.from('guardian_students').select('student_id').eq('guardian_id', g.user_id);
    expect(link.data).toEqual([{ student_id: ids.studentA }]);

    studentClient = await ready(emailFor(u('sa')), sa.temporary_password);
    guardian = await ready(`tel.${phone.replace(/\D/g, '')}@users.${env.domain}`, g.temporary_password);
  });

  it('التسجيل idempotent بنفس client_op_id، ويرفض التسجيل المكرر بمعرف جديد', async () => {
    const op = crypto.randomUUID();
    const first = await admin.rpc('enroll_student', { p_student: ids.studentA, p_circle: ids.circleA, p_client_op_id: op });
    expect(first.error).toBeNull();
    ids.enrollment = (first.data as { id: string }).id;
    ids.version = (first.data as { version: number }).version;
    const again = await admin.rpc('enroll_student', { p_student: ids.studentA, p_circle: ids.circleA, p_client_op_id: op });
    expect(again.error).toBeNull();
    expect((again.data as { id: string }).id).toBe(ids.enrollment);

    const dup = await admin.rpc('enroll_student', { p_student: ids.studentA, p_circle: ids.circleA, p_client_op_id: crypto.randomUUID() });
    expect(dup.error).not.toBeNull();
    const rows = await svc.from('enrollments').select('id').eq('student_id', ids.studentA).eq('status', 'active');
    expect(rows.data).toHaveLength(1);
  });
});

describe('9) عزل المراكز لكل دور', () => {
  it('مشرف المركز أ: يرى طالب أ فقط، ولا يضيف حلقة (D4 مغلق)، ولا يسجّل عبر المراكز', async () => {
    const s = await createUser({ kind: 'staff', full_name: 'مشرف أ', username: u('sup'), membership_role: 'center_supervisor', center_id: centerA });
    supervisor = await ready(emailFor(u('sup')), s.temporary_password);

    const students = await supervisor.from('students').select('id');
    expect(students.data?.map((x) => x.id)).toEqual([ids.studentA]);
    expect((await supervisor.from('circles').select('id')).data?.map((x) => x.id)).toEqual([ids.circleA]);

    const create = await supervisor.rpc('upsert_circle', { p_center: centerA, p_name: 'حلقة المشرف', p_type: 'hifz' });
    expect(create.error).not.toBeNull();
    const cross = await supervisor.rpc('enroll_student', { p_student: ids.studentB, p_circle: ids.circleA });
    expect(cross.error).not.toBeNull();
  });

  it('معلم الحلقة أ: يرى طلاب حلقته فقط، ولا يعدّل تسجيلاً', async () => {
    const t = await createUser({ kind: 'staff', full_name: 'معلم أ', username: u('tea'), membership_role: 'teacher', center_id: centerA });
    const assign = await admin.rpc('assign_circle_teacher', { p_circle: ids.circleA, p_user: t.user_id, p_kind: 'main' });
    expect(assign.error).toBeNull();
    teacher = await ready(emailFor(u('tea')), t.temporary_password);

    const students = await teacher.from('students').select('id');
    expect(students.data?.map((x) => x.id)).toEqual([ids.studentA]);
    const end = await teacher.rpc('end_enrollment', { p_enrollment: ids.enrollment, p_expected_version: ids.version });
    expect(end.error).not.toBeNull();
  });

  it('الطالب يرى نفسه فقط، وولي الأمر يرى ابنه فقط', async () => {
    expect((await studentClient.from('students').select('id')).data?.map((x) => x.id)).toEqual([ids.studentA]);
    expect((await guardian.from('students').select('id')).data?.map((x) => x.id)).toEqual([ids.studentA]);
    expect((await guardian.from('enrollments').select('student_id')).data?.map((x) => x.student_id)).toEqual([ids.studentA]);
    expect((await guardian.from('centers').select('id')).data?.map((x) => x.id)).toEqual([centerA]);
    const write = await guardian.from('students').update({ status: 'left' }).eq('id', ids.studentA);
    expect(write.error ?? (await svc.from('students').select('status').eq('id', ids.studentA).single()).data?.status !== 'left').toBeTruthy();
  });
});

describe('10) إنهاء التسجيل وحالة الطالب', () => {
  it('المدير ينهي التسجيل مرة واحدة فقط', async () => {
    const end = await admin.rpc('end_enrollment', { p_enrollment: ids.enrollment, p_expected_version: ids.version });
    expect(end.error).toBeNull();
    expect((end.data as { status: string }).status).toBe('ended');
    const next = (end.data as { version: number }).version;
    expect((await admin.rpc('end_enrollment', { p_enrollment: ids.enrollment, p_expected_version: next })).error?.message).toBe('invalid_state');
  });

  it('المعلم لا يرى الطالب بعد انتهاء تسجيله', async () => {
    expect((await teacher.from('students').select('id')).data).toEqual([]);
  });
});
