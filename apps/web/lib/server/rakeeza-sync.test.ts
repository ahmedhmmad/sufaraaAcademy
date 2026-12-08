import { describe, expect, it, vi } from 'vitest';
import type { AdminClient } from './admin-client';
import { encryptRakeezaKey } from './rakeeza';
import { attendanceFullFrom, runRakeezaSync } from './rakeeza-sync';

vi.mock('./config', () => ({ academyDomain: () => 'academy.test' }));
vi.mock('./passwords', () => ({ startingPassword: () => 'Temp-Pass-1' }));

const RAW = Buffer.alloc(32, 7).toString('base64');
const json = (body: unknown) => new Response(JSON.stringify(body), { status: 200, headers: { 'content-type': 'application/json' } });
const page = (items: unknown[]) => json({ items, has_more: false, next_cursor: null, server_time: '2026-11-30T00:00:00Z' });

function fakeAdmin(opts: { begin?: Record<string, unknown> } = {}) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const created: string[] = [];
  const results: Record<string, unknown> = {
    admin_rakeeza_begin: { run_id: 'run-1', actor: 'actor-1', cursors: {}, last_seq: 0, ...opts.begin },
    admin_rakeeza_runtime: { base_url: 'https://abc.supabase.co', anon_key: 'anon-public-key-123456', key_enc: encryptRakeezaKey('rkz_secret_integration_key', RAW).token },
    admin_rakeeza_teachers: { teachers: 1, teachers_linked: 1 },
    admin_rakeeza_programs: { sections: 2 },
    admin_rakeeza_students: { counts: { students: 2, students_auto: 1 }, create: [{ rakeeza_id: 's-new', username: '29801011234567' }], errors: [] },
    admin_rakeeza_create_student: { enrolled: 1 },
    admin_rakeeza_attendance: { attendance: 1, attendance_written: 1 },
    admin_rakeeza_finish: null,
  };
  const admin = {
    rpc: vi.fn(async (fn: string, args: Record<string, unknown>) => {
      calls.push({ fn, args });
      return { data: results[fn], error: null };
    }),
    auth: {
      admin: {
        createUser: vi.fn(async (u: { email: string }) => {
          created.push(u.email);
          return { data: { user: { id: 'auth-new' } }, error: null };
        }),
        deleteUser: vi.fn(async () => ({ error: null })),
      },
    },
  } as unknown as AdminClient;
  return { admin, calls, created };
}

function fakeRakeeza(version = 2) {
  const names: string[] = [];
  const fetch = vi.fn(async (url: string) => {
    const name = url.split('/').pop() as string;
    names.push(name);
    switch (name) {
      case 'export_ping':
        return json({ ok: true, schema_version: version });
      case 'export_teachers':
        return page([{ id: 't1', full_name: 'محفّظ', phone: '00966501234567', active: true, updated_at: 'x', deleted: false }]);
      case 'export_programs':
        return page([{ id: 'p1', kind: 'course', name: 'قراءة عربية', sections: [] }]);
      case 'export_students':
        return page([
          { id: 's-old', full_name: 'قديم', national_id: '29801011230000', enrollments: [], extra: {}, updated_at: '2026-11-29T05:00:00Z', deleted: false },
          { id: 's-new', full_name: 'جديد', national_id: '29801011234567', enrollments: [], extra: {}, updated_at: '2026-11-29T06:00:00Z', deleted: false },
        ]);
      case 'export_attendance_daily':
        return page([{ id: 'a1', student_id: 's-old', section_id: 'x', date: '2026-11-29', status: 'present', updated_at: '2026-11-29T07:00:00Z', deleted: false }]);
      case 'export_student_changes':
        return json({ items: [{ seq: 5 }], last_seq: 5, has_more: false });
      default:
        return json({});
    }
  });
  return { fetch: fetch as unknown as typeof globalThis.fetch, names };
}

describe('محرّك مزامنة الركيزة', () => {
  it('بالترتيب: المحفّظون ← الشعب ← الطلاب (وإنشاء الجدد) ← الحضور ← الأحداث، ثم إنهاء التشغيل بمؤشراته', async () => {
    const { admin, calls, created } = fakeAdmin();
    const rk = fakeRakeeza();
    const r = await runRakeezaSync(admin, { trigger: 'manual', by: 'u1', now: new Date('2026-11-30T12:00:00Z'), deps: { fetch: rk.fetch }, rawKey: RAW });

    expect(rk.names).toEqual(['export_ping', 'export_teachers', 'export_programs', 'export_students', 'export_attendance_daily', 'export_student_changes']);
    expect(calls.map((c) => c.fn)).toEqual([
      'admin_rakeeza_begin', 'admin_rakeeza_runtime', 'admin_rakeeza_teachers', 'admin_rakeeza_programs', 'admin_rakeeza_students',
      'admin_rakeeza_create_student', 'admin_rakeeza_attendance', 'admin_rakeeza_finish',
    ]);
    expect(created).toHaveLength(1);
    expect(created[0]).toContain('29801011234567');
    // الهوية لا تصل قاعدتنا نصاً
    const students = calls.find((c) => c.fn === 'admin_rakeeza_students')!.args.p_items as Record<string, unknown>[];
    expect(students.every((s) => !('national_id' in s))).toBe(true);
    const finish = calls.find((c) => c.fn === 'admin_rakeeza_finish')!.args;
    expect(finish.p_ok).toBe(true);
    expect(finish.p_last_seq).toBe(5);
    expect(finish.p_cursors).toMatchObject({ students: '2026-11-29T06:00:00Z', attendance: '2026-11-29T07:00:00Z', students_full_at: '2026-11-30T12:00:00.000Z' });
    expect(r.counts).toMatchObject({ students_created: 1, attendance_written: 1, changes: 1 });
  });

  it('أول تشغيل يسحب الحضور من بدء دورات الركيزة، والتالي آخر 31 يوماً تزايدياً', async () => {
    const first = fakeRakeeza();
    const bodies: Record<string, unknown>[] = [];
    const spy = vi.fn(async (url: string, init: RequestInit) => {
      if (url.endsWith('export_attendance_daily')) bodies.push(JSON.parse(String(init.body)));
      return first.fetch(url, init);
    });
    await runRakeezaSync(fakeAdmin().admin, { trigger: 'timer', by: null, now: new Date('2026-11-30T12:00:00Z'), deps: { fetch: spy as unknown as typeof fetch }, rawKey: RAW });
    expect(bodies[0]).toMatchObject({ p_from: '2026-10-15', p_to: '2026-11-30' });
    expect(bodies[0]).not.toHaveProperty('p_updated_since');

    bodies.length = 0;
    const later = fakeAdmin({ begin: { cursors: { students: '2026-11-29T06:00:00Z', students_full_at: '2026-11-20T00:00:00Z', attendance: '2026-11-29T07:00:00Z' } } });
    await runRakeezaSync(later.admin, { trigger: 'timer', by: null, now: new Date('2026-11-30T12:00:00Z'), deps: { fetch: spy as unknown as typeof fetch }, rawKey: RAW });
    expect(bodies[0]).toMatchObject({ p_from: '2026-10-30', p_to: '2026-11-30', p_updated_since: '2026-11-29T06:55:00.000Z' });
  });

  it('401 يوقف التشغيل كله ويُسجَّل «لم يكتمل»', async () => {
    const { admin, calls } = fakeAdmin();
    const fetch = vi.fn(async () => new Response(JSON.stringify({ code: 'PT401', message: 'invalid integration key' }), { status: 401 }));
    const r = await runRakeezaSync(admin, { trigger: 'manual', by: 'u1', deps: { fetch: fetch as unknown as typeof globalThis.fetch }, rawKey: RAW });
    expect(fetch).toHaveBeenCalledTimes(1);
    expect(r.ok).toBe(false);
    expect(r.errors[0]).toContain('مفتاح التكامل');
    expect(calls.at(-1)).toMatchObject({ fn: 'admin_rakeeza_finish', args: { p_ok: false } });
  });

  it('إصدار عقد أقدم يوقف التشغيل قبل أي سحب، والأحدث يكمل بتنبيه', async () => {
    const old = fakeRakeeza(1);
    const r1 = await runRakeezaSync(fakeAdmin().admin, { trigger: 'manual', by: 'u1', deps: { fetch: old.fetch }, rawKey: RAW });
    expect(old.names).toEqual(['export_ping']);
    expect(r1.ok).toBe(false);
    const neu = fakeRakeeza(3);
    const r2 = await runRakeezaSync(fakeAdmin().admin, { trigger: 'manual', by: 'u1', deps: { fetch: neu.fetch }, rawKey: RAW });
    expect(neu.names).toContain('export_student_changes');
    expect(r2.errors.some((e) => e.includes('أحدث'))).toBe(true);
  });

  it('المزامنة الكاملة: الحضور من أول الشهر الماضي ولا يسبق بدء الدورات', () => {
    expect(attendanceFullFrom(new Date('2027-03-15T10:00:00Z'))).toBe('2027-02-01');
    expect(attendanceFullFrom(new Date('2027-01-05T10:00:00Z'))).toBe('2026-12-01');
    expect(attendanceFullFrom(new Date('2026-11-10T10:00:00Z'))).toBe('2026-10-15');
  });

  it('المزامنة الموقوفة لا يشغّلها المؤقّت', async () => {
    const { admin, calls } = fakeAdmin({ begin: { skipped: 'disabled', run_id: undefined } });
    const r = await runRakeezaSync(admin, { trigger: 'timer', by: null, rawKey: RAW });
    expect(r.skipped).toBe('disabled');
    expect(calls.map((c) => c.fn)).toEqual(['admin_rakeeza_begin']);
  });
});

describe('أجزاء المزامنة (spec/109)', () => {
  it('«الحضور فقط»: لا محفّظين ولا شعب ولا طلاب، ولا يتقدم مؤشر الطلاب، ويُمرَّر الاختيار للبدء', async () => {
    const parts = { structure: false, students_new: false, enrollments: false, profile: false, attendance: true };
    const { admin, calls, created } = fakeAdmin({ begin: { parts } });
    const rk = fakeRakeeza();
    const r = await runRakeezaSync(admin, { trigger: 'manual', by: 'u1', parts, now: new Date('2026-11-30T12:00:00Z'), deps: { fetch: rk.fetch }, rawKey: RAW });

    expect(calls.find((c) => c.fn === 'admin_rakeeza_begin')!.args.p_parts).toEqual(parts);
    expect(rk.names).toEqual(['export_ping', 'export_attendance_daily', 'export_student_changes']);
    expect(calls.map((c) => c.fn)).toEqual(['admin_rakeeza_begin', 'admin_rakeeza_runtime', 'admin_rakeeza_attendance', 'admin_rakeeza_finish']);
    expect(created).toHaveLength(0);
    const finish = calls.find((c) => c.fn === 'admin_rakeeza_finish')!.args;
    expect(finish.p_cursors).toEqual({ attendance: '2026-11-29T07:00:00Z' });
    expect(r.ok).toBe(true);
  });

  it('الطلاب بلا «الجدد»: يُحدَّثون ولا يُنشأ حساب، ولا يتقدم المؤشر', async () => {
    const parts = { structure: true, students_new: false, enrollments: true, profile: true, attendance: false };
    const { admin, calls, created } = fakeAdmin({ begin: { parts } });
    const rk = fakeRakeeza();
    await runRakeezaSync(admin, { trigger: 'manual', by: 'u1', parts, now: new Date('2026-11-30T12:00:00Z'), deps: { fetch: rk.fetch }, rawKey: RAW });

    expect(calls.map((c) => c.fn)).toContain('admin_rakeeza_students');
    expect(calls.map((c) => c.fn)).not.toContain('admin_rakeeza_create_student');
    expect(calls.map((c) => c.fn)).not.toContain('admin_rakeeza_attendance');
    expect(created).toHaveLength(0);
    expect(calls.find((c) => c.fn === 'admin_rakeeza_finish')!.args.p_cursors).toEqual({});
  });
});
