// تشغيلة المشغّل (D183، spec/76): استيراد ملف «بيانات الطلاب» ثم تحويل دخول الطلاب إلى رقم هويتهم، من الخادم نفسه.
//   node scripts/students-form-ops.mjs <rows.json> <actor-uuid> plan|apply
// rows.json: { sha256, file_name, total, rows: [FormRow من lib/import/students-form.ts، بـ national_id صريح] }، ويُحذف بعد التشغيل (فيه هويات).
// البيئة: NEXT_PUBLIC_SUPABASE_URL وSUPABASE_SERVICE_ROLE_KEY وPII_ENCRYPTION_KEY وDEFAULT_TEMP_PASSWORD وNEXT_PUBLIC_ACADEMY_DOMAIN.
// plan: قراءة فقط. apply: ١) حسابات جديدة لمن له هوية صالحة، ٢) الاستيراد في معاملة واحدة، ٣) اسم الدخول = الهوية للطلاب القائمين.
// التقرير يخرج بلا أرقام هوية كاملة (آخر 4 فقط).
import { readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { encryptPii, hashNationalId, lastFour, normalizeNationalId } from './lib/pii.mjs';

const require = createRequire(new URL('../apps/web/package.json', import.meta.url));
const { createClient } = require('@supabase/supabase-js');

const [file, actor, mode] = process.argv.slice(2);
if (!file || !actor || !['plan', 'apply'].includes(mode ?? '')) throw new Error('الاستخدام: students-form-ops.mjs <rows.json> <actor-uuid> plan|apply');
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
const domain = process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
const password = process.env.DEFAULT_TEMP_PASSWORD?.trim();
if (!url || !key) throw new Error('يلزم NEXT_PUBLIC_SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY');
if (mode === 'apply' && (!password || password.length < 8)) throw new Error('DEFAULT_TEMP_PASSWORD غير مضبوط');
const admin = createClient(url, key, { auth: { persistSession: false } });

const src = JSON.parse(readFileSync(file, 'utf8'));
const idOf = new Map(); // row -> رقم الهوية المطبَّع
const rows = src.rows.map((r) => {
  const { national_id, center_name: _c, submitted_at: _s, ...rest } = r;
  if (!national_id) return rest;
  const id = normalizeNationalId(national_id);
  idOf.set(r.row, id);
  return { ...rest, id_enc: encryptPii(id), id_last4: lastFour(id), id_hash: hashNationalId(id) };
});
// HOLD_ROWS=209,229: صفوف تُحجز للمراجعة بقرار المشغّل (لا تُنشأ ولا تُحدَّث) وتدخل طابور /import/review (D184)
const hold = new Set((process.env.HOLD_ROWS ?? '').split(',').map((x) => Number(x.trim())).filter(Boolean));
for (const r of rows) if (hold.has(r.row)) r.force_review = true;
const names = new Map(src.rows.map((r) => [r.row, r.full_name]));
const loginEmail = (u) => `${u}@users.${domain}`;
const must = (r, what) => {
  if (r.error) throw new Error(`${what}: ${r.error.message}`);
  return r.data;
};
const run = async (apply) => must(await admin.rpc('admin_ops_students_form_run', { p_actor: actor, p_rows: rows, p_apply: apply, p_file_sha256: src.sha256, p_file_name: src.file_name, p_total: src.total }), 'students_form_run');

const report = { mode, started: new Date().toISOString() };
const plan = await run(false);
report.plan = plan.summary;
console.log('خطة الاستيراد:', JSON.stringify(plan.summary));
const byRow = new Map(plan.rows.map((p) => [Number(p.row), p]));
const newRows = plan.rows.filter((p) => p.status === 'new').map((p) => Number(p.row));
report.new_without_id = newRows.filter((n) => !idOf.has(n)).map((n) => ({ row: n, name: names.get(n) }));
console.log(`جديد: ${newRows.length} (منهم بلا هوية صالحة: ${report.new_without_id.length})`);

if (mode === 'plan') {
  report.rows = plan.rows.map((p) => ({ row: p.row, name: names.get(Number(p.row)), status: p.status, changes: (p.changes ?? []).map((c) => c.field), warnings: p.warnings, messages: p.messages }));
  writeFileSync(process.env.OPS_REPORT ?? '/root/students-form-plan.json', JSON.stringify(report, null, 1), { mode: 0o600 });
  process.exit(0);
}

// ١) الحسابات الجديدة
report.created = [];
report.create_failed = [];
for (const n of newRows) {
  const id = idOf.get(n);
  if (!id) continue;
  const r = src.rows.find((x) => x.row === n);
  const created = await admin.auth.admin.createUser({ email: loginEmail(id), password, email_confirm: true });
  if (created.error) {
    report.create_failed.push({ row: n, name: r.full_name, stage: 'auth', error: created.error.message });
    continue;
  }
  const userId = created.data.user.id;
  const made = await admin.rpc('admin_ops_create_student', { p_actor: actor, p_user: userId, p_center: r.center_id, p_full_name: r.full_name, p_username: id, p_gender: r.gender ?? '', p_birth: r.birth_date });
  if (made.error) {
    await admin.auth.admin.deleteUser(userId).catch(() => {});
    report.create_failed.push({ row: n, name: r.full_name, stage: 'db', error: made.error.message });
    continue;
  }
  report.created.push({ row: n, name: r.full_name, username_last4: lastFour(id) });
}
console.log(`حسابات أُنشئت: ${report.created.length}، فشلت: ${report.create_failed.length}`);

// ٢) الاستيراد الذري
const applied = await run(true);
report.apply = applied.summary;
report.batch_id = applied.batch_id;
report.rows = applied.rows.map((p) => ({ row: p.row, name: names.get(Number(p.row)), status: p.status, changes: (p.changes ?? []).map((c) => c.field), warnings: p.warnings, messages: p.messages, placement: p.placement }));
console.log('الاستيراد:', JSON.stringify(applied.summary), 'batch', applied.batch_id);

// ٣) اسم الدخول = رقم الهوية للطلاب القائمين
const hashToId = new Map([...idOf.values()].map((id) => [hashNationalId(id), id]));
const cands = must(await admin.rpc('admin_ops_student_login_candidates', { p_hashes: [...hashToId.keys()] }), 'candidates');
report.login = { candidates: cands.length, already: 0, switched: [], failed: [] };
for (const c of cands) {
  const id = hashToId.get(c.hash);
  if (c.username === id) {
    report.login.already++;
    continue;
  }
  const before = await admin.auth.admin.getUserById(c.id);
  const oldEmail = before.data?.user?.email;
  if (before.error || !oldEmail) {
    report.login.failed.push({ name: c.full_name, last4: lastFour(id), stage: 'auth_read', error: before.error?.message ?? 'no_email' });
    continue;
  }
  const upd = await admin.auth.admin.updateUserById(c.id, { email: loginEmail(id), email_confirm: true });
  if (upd.error) {
    report.login.failed.push({ name: c.full_name, last4: lastFour(id), stage: 'auth_update', error: upd.error.message });
    continue;
  }
  const done = await admin.rpc('admin_ops_apply_student_login', { p_actor: actor, p_user: c.id, p_username: id, p_hash: c.hash });
  if (done.error) {
    const back = await admin.auth.admin.updateUserById(c.id, { email: oldEmail, email_confirm: true });
    report.login.failed.push({ name: c.full_name, last4: lastFour(id), stage: 'db', error: done.error.message, email_restored: !back.error });
    continue;
  }
  report.login.switched.push({ name: c.full_name, old_username: c.username, last4: lastFour(id) });
}
console.log(`دخول بالهوية: حُوِّل ${report.login.switched.length}، سابقاً ${report.login.already}، فشل ${report.login.failed.length}`);
report.finished = new Date().toISOString();
writeFileSync(process.env.OPS_REPORT ?? '/root/students-form-report.json', JSON.stringify(report, null, 1), { mode: 0o600 });
