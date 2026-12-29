// قياس زمن صفحة الحلقة (spec/89): كل استدعاء لـ Supabase يتأخر DELAY مللي ثانية، فعدد «الموجات»
// المتتالية = زمن الانتظار الذي يراه المعلم بعدد رحلات الشبكة. ويتحقق أن الاستعلامات نفسها تُنفَّذ كلها.
import { beforeEach, describe, expect, it, vi } from 'vitest';

const DELAY = 40;
const CIRCLE = '11111111-1111-4111-8111-111111111111';
const CENTER = 'c0000000-0000-4000-8000-000000000000';
const TEACHER = 't0000000-0000-4000-8000-000000000000';

interface Call { name: string; at: number }
let calls: Call[] = [];
let t0 = 0;

const ROWS: Record<string, unknown> = {
  circles: { id: CIRCLE, center_id: CENTER, type: 'hifz', name: 'حلقة', version: 1, capacity: 10, programs: ['hifz'], delivery_mode: 'in_person', archived_at: null, centers: { name: 'مركز' } },
  circle_teachers: [{ user_id: TEACHER, kind: 'main', valid_from: '2026-01-01', profiles: { full_name: 'المعلم' } }],
  courses: null,
  enrollments: [{ id: 'e1', version: 1, start_date: '2026-01-01', students: { id: 's1', profiles: { full_name: 'طالب', username: null } } }],
  circle_schedule_slots: [{ weekday: 1, start_time: '16:00:00', end_time: '18:00:00' }],
  'rpc:circle_achievement': { sessions: 1, attendance_rate: 100, actual_pages: 1, expected_pages: 2, indicator: 50, basis: 'plan' },
  'rpc:transfer_targets': [],
  transfer_requests: [],
  center_memberships: [],
  students: [],
  student_work: [{ student_id: 's1', kind: 'new_memorization', quarters: 2 }],
  student_progress: [{ student_id: 's1', current_juz: 30 }],
  'rpc:get_circle_month_export': null,
  'rpc:list_activities': [],
  'rpc:circle_graduates': { state: null, rows: [] },
};

/** منشئ استعلام وهمي: كل دالة ترجعه نفسه، والانتظار (then) يسجّل الاستدعاء ويرد بعد DELAY */
function builder(name: string) {
  let head = false;
  const b: Record<string, unknown> = {};
  const self = new Proxy(b, {
    get(_t, prop) {
      if (prop === 'then') {
        return (res: (v: unknown) => void, rej: (e: unknown) => void) => {
          calls.push({ name: head ? `${name}#count` : name, at: Date.now() - t0 });
          const data = ROWS[name] ?? null;
          setTimeout(() => res({ data, error: null, count: head ? 0 : null }), DELAY);
          void rej;
        };
      }
      return (...args: unknown[]) => {
        if (prop === 'select' && (args[1] as { head?: boolean } | undefined)?.head) head = true;
        return self;
      };
    },
  });
  return self;
}

const supabase = { from: (t: string) => builder(t), rpc: (fn: string) => builder(`rpc:${fn}`) };
let me: unknown;

vi.mock('@/lib/server/session', () => ({ requireSession: async () => ({ supabase, me }) }));
vi.mock('@/lib/server/circle-route', () => ({ enforceCircleRoute: async () => {} }));
vi.mock('next/navigation', () => ({ notFound: () => { throw new Error('NOT_FOUND'); }, redirect: () => { throw new Error('REDIRECT'); } }));

function makeMe(perms: string[]) {
  return {
    profile: { id: TEACHER, full_name: 'المعلم', username: null, phone: null, email: null, gender: null },
    global_roles: [],
    memberships: [{ center_id: CENTER, role: perms.length ? 'supervisor' : 'teacher' }],
    effective_permissions: perms.map((permission) => ({ permission, center_id: CENTER })),
  };
}

async function run(tab: string) {
  const { default: CirclePage } = await import('./page');
  calls = [];
  t0 = Date.now();
  await CirclePage({ params: Promise.resolve({ id: CIRCLE }), searchParams: Promise.resolve({ tab }) });
  const elapsed = Date.now() - t0;
  // الموجة = ترتيب الاستدعاء في سلسلة الانتظار (الاستدعاءات المتوازية في الموجة نفسها)
  const waves = new Set(calls.map((c) => Math.floor(c.at / DELAY))).size;
  return { elapsed, waves, names: calls.map((c) => c.name).sort() };
}

describe('صفحة الحلقة: رحلات الشبكة المتتالية', () => {
  beforeEach(() => {
    me = makeMe([]);
  });

  it('المعلم (تبويب الطلاب): كل الاستعلامات في موجتين', async () => {
    const r = await run('students');
    console.info(`[latency] teacher/students: ${r.waves} waves, ${r.elapsed}ms, ${r.names.length} calls`);
    expect(r.names).toEqual(
      ['circle_schedule_slots', 'circle_teachers', 'circles', 'courses', 'enrollments', 'rpc:circle_achievement', 'rpc:circle_graduates', 'rpc:transfer_targets', 'student_progress', 'student_work', 'transfer_requests'].sort(),
    );
    expect(r.waves).toBeLessThanOrEqual(2);
  });

  it('المعلم (سجل المتابعة): دالة التبويب في الموجة الأولى', async () => {
    const r = await run('sheet');
    console.info(`[latency] teacher/sheet: ${r.waves} waves, ${r.elapsed}ms`);
    expect(r.names).toContain('rpc:get_circle_month_export');
    expect(r.waves).toBeLessThanOrEqual(2);
  });

  it('مشرف المركز (بيانات الحلقة): عدّ السجلات بالتوازي', async () => {
    me = makeMe(['circles.manage', 'enrollments.manage', 'recitation.write']);
    const r = await run('info');
    console.info(`[latency] manager/info: ${r.waves} waves, ${r.elapsed}ms, ${r.names.length} calls`);
    expect(r.names).toEqual(
      [
        'center_memberships', 'circle_schedule_slots', 'circle_teachers', 'circles', 'courses', 'enrollments', 'enrollments', 'exams#count', 'monthly_reports#count',
        'rpc:circle_achievement', 'rpc:circle_graduates', 'student_attendance#count', 'student_progress', 'student_work', 'student_work#count', 'students', 'weekly_attendance#count',
      ].sort(),
    );
    expect(r.waves).toBeLessThanOrEqual(2);
  });
});
