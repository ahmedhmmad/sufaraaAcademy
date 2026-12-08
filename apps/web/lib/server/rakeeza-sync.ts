// محرّك مزامنة الركيزة (D231، spec/93 §3): يسحب من واجهة تصديرهم ويمرّر لدوال admin_rakeeza_* في قاعدتنا بدور الخدمة.
// الترتيب: المحفّظون ← الشعب (تحتاج ربط المحفّظين) ← الطلاب (تحتاج ربط الشعب) ← الحضور (يحتاج ربط الطلاب) ← سجل الأحداث.
// تشغيل واحد في كل مرة (قفل في القاعدة)، و401/403 يوقفه كله، وما سواه يُسجَّل خطأً لخطوته وتكمل الخطوات المستقلة.
import { usernameToLoginEmail } from '@/lib/identity';
import type { AdminClient } from './admin-client';
import { academyDomain } from './config';
import { startingPassword } from './passwords';
import {
  chunks,
  decryptRakeezaKey,
  maxUpdatedAt,
  rakeezaClient,
  RakeezaError,
  rakeezaMessage,
  sinceWithOverlap,
  studentForDb,
  type ClientDeps,
  type RkStudent,
  type RkTeacher,
} from './rakeeza';

/** إصدار عقد واجهة التصدير الذي كُتب له هذا المحرّك (spec/rakeeza-export-api.md) */
export const RAKEEZA_SCHEMA_VERSION = 2;

/** بدء دورات الركيزة (D-2026-11-12): أول سحب للحضور منه */
export const RAKEEZA_ATTENDANCE_START = '2026-10-15';
const FULL_STUDENTS_EVERY_MS = 30 * 24 * 3600_000;

export interface SyncResult {
  ok: boolean;
  skipped?: string;
  run_id?: string;
  counts: Record<string, number>;
  errors: string[];
}

type Runtime = { base_url: string; anon_key: string; key_enc: string };
type Begin = { run_id?: string; skipped?: string; actor: string; cursors: Record<string, string>; last_seq: number; full?: boolean; parts?: Partial<SyncParts> };

/** spec/109: أجزاء المزامنة */
export interface SyncParts { structure: boolean; students_new: boolean; enrollments: boolean; profile: boolean; attendance: boolean }
export const ALL_PARTS: SyncParts = { structure: true, students_new: true, enrollments: true, profile: true, attendance: true };

async function rpc<T>(admin: AdminClient, fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin.rpc(fn, args);
  if (error) throw new Error(`${fn}: ${error.message}${error.details ? ` (${error.details})` : ''}`);
  return data as T;
}

const add = (into: Record<string, number>, from: Record<string, unknown> | undefined) => {
  for (const [k, v] of Object.entries(from ?? {})) if (typeof v === 'number') into[k] = (into[k] ?? 0) + v;
};

const ymd = (d: Date) => d.toISOString().slice(0, 10);

/** «مزامنة كاملة»: الحضور من أول الشهر الماضي (spec/93 §4)، ولا يسبق بدء دورات الركيزة */
export function attendanceFullFrom(now: Date): string {
  const d = ymd(new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1)));
  return d < RAKEEZA_ATTENDANCE_START ? RAKEEZA_ATTENDANCE_START : d;
}

export async function runRakeezaSync(
  admin: AdminClient,
  opts: { trigger: 'manual' | 'timer'; by: string | null; full?: boolean; parts?: Partial<SyncParts> | null; now?: Date; deps?: ClientDeps; rawKey?: string },
): Promise<SyncResult> {
  const begin = await rpc<Begin>(admin, 'admin_rakeeza_begin', { p_trigger: opts.trigger, p_by: opts.by, p_full: opts.full === true, p_parts: opts.parts ?? null });
  // spec/109: الأجزاء التي يشملها التشغيل (الناقص مفعَّل)
  const parts: SyncParts = { ...ALL_PARTS, ...(begin.parts ?? {}) };
  const studentsAll = parts.students_new && parts.enrollments && parts.profile;
  const studentsAny = parts.students_new || parts.enrollments || parts.profile;
  if (begin.skipped || !begin.run_id) return { ok: true, skipped: begin.skipped ?? 'disabled', counts: {}, errors: [] };
  const runId = begin.run_id;
  const actor = begin.actor;
  const now = opts.now ?? new Date();
  const counts: Record<string, number> = {};
  const errors: string[] = [];
  const cursors: Record<string, string> = {};
  let lastSeq: number | null = null;
  let fatal = false;
  let stepFailed = false;

  const step = async (name: string, fn: () => Promise<void>) => {
    if (fatal) return;
    try {
      await fn();
    } catch (e) {
      if (e instanceof RakeezaError && e.fatal) fatal = true;
      stepFailed = true;
      errors.push(`${name}: ${rakeezaMessage(e)}`);
    }
  };

  try {
    const rt = await rpc<Runtime>(admin, 'admin_rakeeza_runtime', {});
    const client = rakeezaClient({ baseUrl: rt.base_url, anonKey: rt.anon_key, integrationKey: decryptRakeezaKey(rt.key_enc, opts.rawKey) }, opts.deps);

    // 0. إصدار العقد: الأقدم يوقف التشغيل، والأحدث يكمل وينبّه (الإضافات لا تكسر المستهلك)
    const ping = await client.call<{ schema_version?: number }>('export_ping');
    const version = Number(ping?.schema_version ?? 0);
    if (version < RAKEEZA_SCHEMA_VERSION) {
      throw new RakeezaError(403, 'schema_version', `إصدار عقد الركيزة ${version} أقدم من ${RAKEEZA_SCHEMA_VERSION}: أُوقفت المزامنة`);
    }
    if (version > RAKEEZA_SCHEMA_VERSION) {
      errors.push(`تنبيه: إصدار عقد الركيزة ${version} أحدث من ${RAKEEZA_SCHEMA_VERSION}؛ أكملت المزامنة بالحقول المعروفة (راجع spec/rakeeza-export-api.md)`);
    }

    // 1. المحفّظون (كاملاً كل مرة: قليلون)
    if (parts.structure) await step('المحفّظون', async () => {
      const { items } = await client.all<RkTeacher>('export_teachers', { p_limit: 500 });
      for (const part of chunks(items, 500)) add(counts, await rpc(admin, 'admin_rakeeza_teachers', { p_actor: actor, p_items: part }));
    });

    // 2. الشعب (كاملاً كل مرة)
    if (parts.structure) await step('الشعب', async () => {
      const { items } = await client.all<Record<string, unknown>>('export_programs', { p_limit: 500 });
      add(counts, await rpc(admin, 'admin_rakeeza_programs', { p_actor: actor, p_items: items }));
    });

    // 3. الطلاب: تزايدي، وكاملاً أول مرة وكل 30 يوماً وبعد أي قرار ربط من الصفحة
    if (studentsAny) await step('الطلاب', async () => {
      const fullAt = begin.cursors.students_full_at ? Date.parse(begin.cursors.students_full_at) : NaN;
      const full = !begin.cursors.students || !Number.isFinite(fullAt) || now.getTime() - fullAt > FULL_STUDENTS_EVERY_MS;
      const since = full ? null : sinceWithOverlap(begin.cursors.students);
      let latest: string | null = begin.cursors.students ?? null;
      const byId = new Map<string, Record<string, unknown>>();
      const toCreate: { rakeeza_id: string; username: string }[] = [];
      await client.all<RkStudent>('export_students', { p_limit: 200, ...(since ? { p_updated_since: since } : {}) }, async (page) => {
        latest = maxUpdatedAt(page, latest);
        const items = page.map((s) => studentForDb(s, opts.rawKey));
        for (const i of items) byId.set(String(i.id), i);
        const r = await rpc<{ counts: Record<string, number>; create: typeof toCreate; errors: { name: string; message: string }[] }>(
          admin, 'admin_rakeeza_students', { p_actor: actor, p_items: items });
        add(counts, r.counts);
        toCreate.push(...r.create);
        for (const e of r.errors) errors.push(`الطالب «${e.name}»: ${e.message}`);
      });
      // الجدد: حساب دخول باسم = الهوية والكلمة الافتراضية (D170)، ثم الملف والتسجيل في معاملة واحدة
      for (const c of parts.students_new ? toCreate : []) {
        const item = byId.get(c.rakeeza_id);
        if (!item) continue;
        const created = await admin.auth.admin.createUser({
          email: usernameToLoginEmail(c.username, academyDomain()),
          password: startingPassword(false),
          email_confirm: true,
        });
        if (created.error) {
          errors.push(`إنشاء «${String(item.full_name)}»: ${/already|registered|exists/i.test(created.error.message) ? 'رقم الهوية اسم دخول لحساب آخر' : created.error.message}`);
          continue;
        }
        const userId = created.data.user.id;
        const { error } = await admin.rpc('admin_rakeeza_create_student', { p_actor: actor, p_user: userId, p_username: c.username, p_item: item });
        if (error) {
          await admin.auth.admin.deleteUser(userId).catch(() => {});
          errors.push(`إنشاء «${String(item.full_name)}»: ${error.message}`);
          continue;
        }
        counts.students_created = (counts.students_created ?? 0) + 1;
      }
      // جزء من الطلاب مطفأ: لا يتقدم المؤشر، فيلتقط التشغيل الذي يشمله ما فات
      if (studentsAll && latest) cursors.students = latest;
      if (studentsAll && full) cursors.students_full_at = now.toISOString();
    });

    // 4. الحضور: آخر 31 يوماً تزايدياً، و«مزامنة كاملة» من أول الشهر الماضي، وأول مرة (أو بعد قرار ربط) من بدء دورات الركيزة
    if (parts.attendance) await step('الحضور', async () => {
      const first = !begin.cursors.attendance;
      const from = begin.full
        ? attendanceFullFrom(now)
        : first
          ? RAKEEZA_ATTENDANCE_START
          : ymd(new Date(now.getTime() - 31 * 24 * 3600_000));
      const since = first ? null : sinceWithOverlap(begin.cursors.attendance);
      let latest: string | null = begin.cursors.attendance ?? null;
      // المدى الأقصى عندهم 366 يوماً
      for (let start = new Date(`${from}T00:00:00Z`); ymd(start) <= ymd(now); start = new Date(start.getTime() + 366 * 24 * 3600_000)) {
        const endMs = Math.min(start.getTime() + 365 * 24 * 3600_000, now.getTime());
        await client.all<Record<string, unknown> & { updated_at?: string }>(
          'export_attendance_daily',
          { p_from: ymd(start), p_to: ymd(new Date(endMs)), p_limit: 1000, ...(since ? { p_updated_since: since } : {}) },
          async (page) => {
            latest = maxUpdatedAt(page, latest);
            add(counts, await rpc(admin, 'admin_rakeeza_attendance', { p_actor: actor, p_items: page }));
          },
        );
      }
      if (latest) cursors.attendance = latest;
    });

    // 5. سجل الأحداث: للتتبع (الحالة من خطوة الطلاب)
    await step('سجل الأحداث', async () => {
      let seq = begin.last_seq ?? 0;
      for (let i = 0; i < 1000; i++) {
        const r = await client.call<{ items: unknown[]; last_seq: number | null; has_more: boolean }>('export_student_changes', { p_since_seq: seq, p_limit: 1000 });
        counts.changes = (counts.changes ?? 0) + r.items.length;
        if (r.last_seq != null) seq = r.last_seq;
        if (!r.has_more) break;
      }
      lastSeq = seq;
    });
  } catch (e) {
    errors.push(rakeezaMessage(e));
    fatal = true;
  }

  // «فشل» = خطوة لم تكتمل (مفتاح، أو شبكة، أو خطأ عام)؛ أخطاء طالب بعينه تُذكر ولا تُفشل التشغيل
  const ok = !fatal && !stepFailed;
  await admin.rpc('admin_rakeeza_finish', {
    p_run: runId, p_ok: ok, p_counts: counts, p_errors: errors.slice(0, 200), p_cursors: cursors, p_last_seq: lastSeq,
  });
  return { ok, run_id: runId, counts, errors };
}
