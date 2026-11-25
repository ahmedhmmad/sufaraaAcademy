// D170 (spec/69): تحويل دخول المعلمين في ملف المالك إلى رقم الهوية، تشغيلة واحدة يطلقها المشغّل من الخادم نفسه.
// معطَّل ما لم يُضبط TEACHER_IDS_SECRET (≥ 24 حرفاً، يُولَّد على الخادم ويُزال بعد التشغيل)، ويُستدعى بترويسة x-ops-secret.
// الجسم: { actor: معرّف مدير عام، rows: [{row, name, center, phone, national_id}], apply: false|true }.
// apply=false (الافتراضي) يعيد الخطة فقط. apply=true لكل صف جاهز: فحص القاعدة بلا كتابة (D175)، ثم بريد الدخول الاصطناعي
// من الرقم والكلمة الافتراضية في Auth، ثم اسم المستخدم والرقم مشفراً وإلزام التغيير في القاعدة، ثم إنهاء جلساته.
// صف needs_reconcile (رفضته القاعدة بعد تغيير Auth) يُراجع يدوياً. التقرير بلا أرقام هوية (آخر 4 فقط).
import { timingSafeEqual } from 'node:crypto';
import { NextResponse } from 'next/server';
import { z } from 'zod';
import { usernameToLoginEmail } from '@/lib/identity';
import { createAdminClient } from '@/lib/server/admin-client';
import { academyDomain } from '@/lib/server/config';
import { defaultTempPassword } from '@/lib/server/passwords';
import { encryptPii, hashNationalId } from '@/lib/server/pii';
import { applyTeacherRow, planRows, type Candidate, type PlannedRow } from '@/lib/server/teacher-ids';

export const runtime = 'nodejs';
export const maxDuration = 300;

const body = z
  .object({
    actor: z.string().uuid(),
    apply: z.boolean().default(false),
    rows: z
      .array(
        z.object({
          row: z.number().int(),
          name: z.string().max(200),
          center: z.string().max(200).nullish(),
          phone: z.string().max(40).nullish(),
          national_id: z.string().max(40),
          account_id: z.string().uuid().nullish(),
        }),
      )
      .min(1)
      .max(500),
  })
  .strict();

function authorized(request: Request): boolean {
  const secret = process.env.TEACHER_IDS_SECRET?.trim();
  const got = request.headers.get('x-ops-secret') ?? '';
  if (!secret || secret.length < 24) return false;
  const a = Buffer.from(secret);
  const b = Buffer.from(got);
  return a.length === b.length && timingSafeEqual(a, b);
}

/** ما يخرج في التقرير: بلا الرقم كاملاً. */
function publicRow(p: PlannedRow, extra: Record<string, unknown> = {}) {
  const { national_id: _omit, ...rest } = p;
  return { ...rest, ...extra };
}

export async function POST(request: Request) {
  if (!authorized(request)) return NextResponse.json({ code: 'forbidden' }, { status: 403 });
  const parsed = body.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ code: 'validation_failed', details: parsed.error.flatten() }, { status: 422 });
  const { actor, apply, rows } = parsed.data;
  const password = defaultTempPassword();
  if (apply && !password) return NextResponse.json({ code: 'invalid_state', details: { reason: 'default_password_not_set' } }, { status: 409 });

  const admin = createAdminClient();
  const domain = academyDomain();
  const hash = (id: string) => hashNationalId(id);

  // المرشحون أولاً، ثم الأسماء والبصمات المحجوزة للأرقام المطبَّعة
  const { data: candData, error: candErr } = await admin.rpc('admin_teacher_login_candidates', { p_usernames: [], p_hashes: [] });
  if (candErr) return NextResponse.json({ code: 'internal', message: candErr.message }, { status: 500 });
  const cands = (candData as { teachers: Candidate[] }).teachers;
  // جولة أولى لمعرفة الأرقام المطبَّعة، ثم البصمات المحجوزة لها
  const first = planRows(rows, cands, hash, { usernames: {}, hashes: {} });
  const ids = [...new Set(first.flatMap((p) => (p.national_id ? [p.national_id] : [])))];
  const { data: takenData, error: takenErr } = await admin.rpc('admin_teacher_login_candidates', {
    p_usernames: ids.map((x) => x.toLowerCase()),
    p_hashes: ids.map(hash),
  });
  if (takenErr) return NextResponse.json({ code: 'internal', message: takenErr.message }, { status: 500 });
  const taken = takenData as { usernames_taken: Record<string, string>; hashes_taken: Record<string, string> };
  const plan = planRows(rows, cands, hash, { usernames: taken.usernames_taken, hashes: taken.hashes_taken });

  const results: Record<string, unknown>[] = [];
  for (const p of plan) {
    if (!apply || p.status !== 'ready') {
      results.push(publicRow(p));
      continue;
    }
    const userId = p.account!.id;
    const args = {
      p_actor: actor,
      p_user: userId,
      p_username: p.username,
      p_token: encryptPii(p.national_id!),
      p_last4: p.last4,
      p_hash: hash(p.national_id!),
    };
    const msg = (e: { message: string } | null) => (e ? e.message : null);
    // D175: فحص القاعدة أولاً، ثم Auth، ثم القاعدة (lib/server/teacher-ids.ts)
    const outcome = await applyTeacherRow({
      check: async () => ({ error: msg((await admin.rpc('admin_check_teacher_login', args)).error) }),
      getEmail: async () => {
        const r = await admin.auth.admin.getUserById(userId);
        return { email: r.data.user?.email ?? null, error: r.error ? r.error.message : r.data.user ? null : 'not_found' };
      },
      setAuth: async () => ({
        error: msg((await admin.auth.admin.updateUserById(userId, { email: usernameToLoginEmail(p.username!, domain), email_confirm: true, password: password! })).error),
      }),
      restoreEmail: async (email) => ({ error: msg((await admin.auth.admin.updateUserById(userId, { email, email_confirm: true })).error) }),
      apply: async () => ({ error: msg((await admin.rpc('admin_apply_teacher_login', args)).error) }),
      revokeSessions: async () => ({ error: msg((await admin.rpc('admin_revoke_sessions', { p_user: userId })).error) }),
    });
    results.push(publicRow(p, outcome));
  }

  const counts: Record<string, number> = {};
  for (const r of results) counts[String(r.status)] = (counts[String(r.status)] ?? 0) + 1;
  return NextResponse.json({ apply, counts, rows: results });
}
