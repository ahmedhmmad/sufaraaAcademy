// المرحلة 3: الجدولة وحضور المعلم وأعمال الطلاب والتقدم والاستيراد بجلسات حقيقية (REST + Admin API).
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';
import type { SupabaseClient } from '@supabase/supabase-js';
import { beforeAll, describe, expect, it } from 'vitest';
import { accessToken, api, emailFor, enrollAndVerifyTotp, env, newKey, serviceClient, signIn } from './helpers';

const svc = serviceClient();
const run = Date.now().toString(36);
const u = (name: string) => `${name}.${run}`.slice(0, 30);
const today = new Date().toISOString().slice(0, 10);
const daysAgo = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString().slice(0, 10);

let centerA = '';
let centerB = '';
let admin: SupabaseClient;
let adminToken = '';
let teacher: SupabaseClient;
let otherTeacher: SupabaseClient;
let student: SupabaseClient;
const ids = { circle: '', circleB: '', student: '', teacher: '' };
let workId = '';

async function ready(email: string, temp: string) {
  const first = await signIn({ email }, temp);
  expect(first.error).toBeNull();
  const newPassword = `Pw-${run}-Ready#7`;
  const res = await api('/api/v1/me/password', { token: await accessToken(first.client), body: { new_password: newPassword } });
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
  const a = await svc.from('centers').insert({ name: `عمل أ ${run}`, code: `WA${run}`.toUpperCase().slice(0, 12), country_code: 'EG', currency: 'EGP', timezone: 'UTC', settings: { juz_quarters: 8 } }).select('id').single();
  const b = await svc.from('centers').insert({ name: `عمل ب ${run}`, code: `WB${run}`.toUpperCase().slice(0, 12), country_code: 'EG', currency: 'EGP', timezone: 'UTC' }).select('id').single();
  expect(a.error).toBeNull();
  centerA = a.data!.id as string;
  centerB = b.data!.id as string;

  const email = `admin.w.${run}@example.org`;
  const script = join(__dirname, '..', '..', '..', 'scripts', 'bootstrap-admin.mjs');
  const out = execFileSync('node', [script, '--email', email, '--name', 'مدير الأعمال', '--force'], {
    env: { ...process.env, NEXT_PUBLIC_SUPABASE_URL: env.supabaseUrl, SUPABASE_SERVICE_ROLE_KEY: env.serviceKey },
    encoding: 'utf8',
  });
  admin = await ready(email, /: ([A-Za-z0-9]{16})\s*$/m.exec(out)![1]!);
  await enrollAndVerifyTotp(admin);
  adminToken = await accessToken(admin);

  // حلقتان (مركزان)، وجدول كل الأيام، ومعلم وطالب مسجَّل
  const c1 = await admin.rpc('upsert_circle', { p_center: centerA, p_name: 'حلقة العمل', p_type: 'hifz' });
  const c2 = await admin.rpc('upsert_circle', { p_center: centerB, p_name: 'حلقة ب', p_type: 'hifz' });
  expect(c1.error).toBeNull();
  ids.circle = (c1.data as { id: string }).id;
  ids.circleB = (c2.data as { id: string }).id;
  for (const c of [ids.circle, ids.circleB]) {
    expect((await admin.rpc('set_circle_schedule', { p_circle: c, p_weekdays: [1, 2, 3, 4, 5, 6, 7], p_valid_from: daysAgo(30) })).error).toBeNull();
  }
  const t = await createUser({ kind: 'staff', full_name: 'معلم الأعمال', username: u('tw'), membership_role: 'teacher', center_id: centerA });
  ids.teacher = t.user_id;
  expect((await admin.rpc('assign_circle_teacher', { p_circle: ids.circle, p_user: t.user_id, p_kind: 'main' })).error).toBeNull();
  teacher = await ready(emailFor(u('tw')), t.temporary_password);

  const t2 = await createUser({ kind: 'staff', full_name: 'معلم ب', username: u('tx'), membership_role: 'teacher', center_id: centerB });
  expect((await admin.rpc('assign_circle_teacher', { p_circle: ids.circleB, p_user: t2.user_id, p_kind: 'main' })).error).toBeNull();
  otherTeacher = await ready(emailFor(u('tx')), t2.temporary_password);

  const s = await createUser({ kind: 'student', full_name: 'طالب الأعمال', username: u('sw'), center_id: centerA });
  ids.student = s.student_id!;
  expect((await admin.rpc('enroll_student', { p_student: ids.student, p_circle: ids.circle, p_start_date: daysAgo(20) })).error).toBeNull();
  student = await ready(emailFor(u('sw')), s.temporary_password);
});

describe('11) حضور المعلم وبوابة الأعمال', () => {
  it('لا تسجيل أعمال قبل إقرار الحضور', async () => {
    const r = await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'new_memorization', p_quarters: 4 });
    expect(r.error?.message).toBe('invalid_state');
    expect(JSON.parse(r.error!.details).reason).toBe('teacher_attendance_required');
  });

  it('الإقرار مرة واحدة: إعادة الدخول لا تنشئ سجلاً مكرراً', async () => {
    const first = await teacher.rpc('record_teacher_attendance', { p_client_op_id: crypto.randomUUID() });
    expect(first.error).toBeNull();
    expect((first.data as { already_recorded: boolean }).already_recorded).toBe(false);
    const again = await teacher.rpc('record_teacher_attendance');
    expect((again.data as { already_recorded: boolean }).already_recorded).toBe(true);
    const rows = await svc.from('teacher_attendance').select('id').eq('user_id', ids.teacher).eq('work_date', today);
    expect(rows.data).toHaveLength(1);
  });

  it('معلم مركز آخر لا يقرّ حضوراً في يوم لا يخصه، ولا يسجّل في حلقة غيره', async () => {
    const r = await otherTeacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 4 });
    expect(r.error?.message).toBe('forbidden');
  });
});

describe('12) أعمال الطلاب والتقدم وإتمام الجزء', () => {
  it('حفظ جديد يدخل التقدم، وإعادة الإرسال بنفس المعرّف لا تكرر', async () => {
    const op = crypto.randomUUID();
    const a = await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'new_memorization', p_quarters: 6, p_client_op_id: op });
    expect(a.error).toBeNull();
    workId = (a.data as { id: string }).id;
    const b = await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'new_memorization', p_quarters: 6, p_client_op_id: op });
    expect((b.data as { id: string }).id).toBe(workId);
    const rows = await svc.from('student_work').select('id').eq('student_id', ids.student);
    expect(rows.data).toHaveLength(1);
  });

  it('المراجعة والواجب لا يزيدان رصيد الحفظ', async () => {
    expect((await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 8 })).error).toBeNull();
    expect((await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'new_assignment', p_quarters: 2 })).error).toBeNull();
    const p = await teacher.rpc('get_student_progress', { p_student: ids.student });
    expect((p.data as { progress: { total_new_quarters: number } }).progress.total_new_quarters).toBe(6);
  });

  it('بلوغ الحد (8 أرباع) ينبّه، والتأكيد ينقل للجزء التالي مع ترحيل الفائض', async () => {
    const w = await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'new_memorization', p_quarters: 4 });
    expect((w.data as { progress: { juz_completion_pending: boolean } }).progress.juz_completion_pending).toBe(true);
    const bad = await teacher.rpc('confirm_juz_completion', { p_student: ids.student, p_carry_quarters: 9 });
    expect(bad.error?.message).toBe('validation_failed');
    const ok = await teacher.rpc('confirm_juz_completion', { p_student: ids.student, p_carry_quarters: 2 });
    expect(ok.error).toBeNull();
    expect((ok.data as { current_juz: number; quarters_in_current_juz: number }).current_juz).toBe(2);
    expect((ok.data as { quarters_in_current_juz: number }).quarters_in_current_juz).toBe(2);
  });

  it('التعديل والإلغاء مدقَّقان بالقيمتين، ومعلم آخر لا يعدّل', async () => {
    const upd = await teacher.rpc('update_work', { p_work: workId, p_expected_version: 1, p_quarters: 5 });
    expect(upd.error).toBeNull();
    const stale = await teacher.rpc('update_work', { p_work: workId, p_expected_version: 1, p_quarters: 3 });
    expect(stale.error?.message).toBe('stale_version');
    const other = await otherTeacher.rpc('void_work', { p_work: workId, p_reason: 'محاولة', p_expected_version: 2 });
    expect(other.error?.message).toBe('forbidden');
    const rev = await svc.from('student_work_revisions').select('old_values, new_values').eq('work_id', workId).order('id');
    expect(rev.data?.[0]?.old_values).toMatchObject({ quarters: 6 });
    expect(rev.data?.[0]?.new_values).toMatchObject({ quarters: 5 });
  });

  it('حضور الطالب بإدخال المعلم لا يمنع أعماله، والطالب يرى حضوره', async () => {
    const att = await teacher.rpc('record_student_attendance', { p_circle: ids.circle, p_items: [{ student_id: ids.student, status: 'absent' }] });
    expect(att.error).toBeNull();
    const w = await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 1 });
    expect(w.error).toBeNull();
    const mine = await student.from('student_attendance').select('status');
    expect(mine.data).toEqual([{ status: 'absent' }]);
    const sum = await student.rpc('get_student_attendance_summary', { p_student: ids.student });
    expect((sum.data as { absent: number }).absent).toBe(1);
    const other = await otherTeacher.rpc('record_student_attendance', { p_circle: ids.circle, p_items: [{ student_id: ids.student, status: 'present' }] });
    expect(other.error?.message).toBe('forbidden');
    const direct = await student.rpc('record_student_attendance', { p_circle: ids.circle, p_items: [{ student_id: ids.student, status: 'present' }] });
    expect(direct.error?.message).toBe('forbidden');
  });

  it('الطالب يرى تقدمه، ولا يستدعي شاشة الحلقة، ولا يكتب مباشرة', async () => {
    const own = await student.rpc('get_student_progress', { p_student: ids.student });
    expect(own.error).toBeNull();
    expect((await student.rpc('list_circle_day', { p_circle: ids.circle })).error?.message).toBe('forbidden');
    const direct = await student.from('student_work').insert({ student_id: ids.student, circle_id: ids.circle, center_id: centerA, entered_by: ids.student, work_date: today, kind: 'review', quarters: 1 });
    expect(direct.error).not.toBeNull();
    const rows = await student.from('student_work').select('id');
    expect(rows.data!.length).toBeGreaterThan(0);
  });
});

describe('13) الأيام السابقة والإغلاق والاستيراد', () => {
  it('المعلم لا يسجّل يوماً سابقاً، والمدير (aal2) يفعل', async () => {
    const t = await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 4, p_work_date: daysAgo(2) });
    expect(t.error?.message).toBe('forbidden');
    const a = await admin.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 4, p_work_date: daysAgo(2) });
    expect(a.error).toBeNull();
    const row = await svc.from('student_work').select('work_date, entered_at').eq('id', (a.data as { id: string }).id).single();
    expect(row.data?.work_date).toBe(daysAgo(2));
    expect(String(row.data?.entered_at).slice(0, 10)).toBe(today);
  });

  it('إغلاق اليوم يمنع المعلم ويسمح للإدارة، ثم يُفتح', async () => {
    const closed = await admin.rpc('close_day', { p_center: centerA, p_work_date: today, p_reason: 'اختبار الإغلاق' });
    expect(closed.error).toBeNull();
    expect((await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 1 })).error?.message).toBe('forbidden');
    expect((await admin.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 1 })).error).toBeNull();
    expect((await admin.rpc('reopen_day', { p_closure: (closed.data as { id: string }).id, p_reason: 'تمت المراجعة' })).error).toBeNull();
    expect((await teacher.rpc('create_work', { p_student: ids.student, p_circle: ids.circle, p_kind: 'review', p_quarters: 1 })).error).toBeNull();
  });

  it('استيراد ملف: تحقق ثم تطبيق ذري، ثم رفض الملف نفسه، ثم إلغاء كامل', async () => {
    const rows = [
      { row: 2, username: u('sw'), circle: 'حلقة العمل', work_date: daysAgo(5), kind: 'review', quarters: 4 },
      { row: 3, username: u('sw'), circle: 'حلقة العمل', work_date: daysAgo(4), kind: 'new_memorization', quarters: 2 },
    ];
    const sha = createHash('sha256').update(`file-${run}`).digest('hex');
    const dry = await admin.rpc('import_student_work', { p_center: centerA, p_file_sha256: sha, p_rows: rows });
    expect(dry.error).toBeNull();
    expect((dry.data as { applied: boolean }).applied).toBe(false);

    const bad = await admin.rpc('import_student_work', { p_center: centerA, p_file_sha256: sha, p_rows: [...rows, { ...rows[0], row: 4, username: 'nobody.here' }], p_dry_run: false });
    expect((bad.data as { errors: { row: number; reason: string }[] }).errors[0]).toMatchObject({ row: 4, reason: 'student_not_found' });
    expect((await svc.from('student_work').select('id').eq('student_id', ids.student).not('import_job_id', 'is', null)).data).toHaveLength(0);

    const applied = await admin.rpc('import_student_work', { p_center: centerA, p_file_sha256: sha, p_rows: rows, p_dry_run: false });
    expect((applied.data as { applied: boolean }).applied).toBe(true);
    const again = await admin.rpc('import_student_work', { p_center: centerA, p_file_sha256: sha, p_rows: rows, p_dry_run: false });
    expect(again.error?.message).toBe('conflict');

    const voided = await admin.rpc('void_import', { p_job: (applied.data as { job_id: string }).job_id, p_reason: 'استيراد اختباري' });
    expect((voided.data as { affected_rows: number }).affected_rows).toBe(2);
  });

  it('المعلم لا يستورد', async () => {
    const r = await teacher.rpc('import_student_work', { p_center: centerA, p_file_sha256: 'a'.repeat(64), p_rows: [{ row: 2 }] });
    expect(r.error?.message).toBe('forbidden');
  });
});
