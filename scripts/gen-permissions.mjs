// يولّد migration كتالوج الصلاحيات من docs/spec/permissions.yaml (المصدر الوحيد للمصفوفة).
//   node scripts/gen-permissions.mjs          يكتب الملف
//   node scripts/gen-permissions.mjs --check  يفشل إذا كان الملف المولَّد قديماً (للـ CI)
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { parse } from 'yaml';

const SRC = 'docs/spec/permissions.yaml';
// صلاحيات المرحلة 1 في الملف الأصلي (لا يُعدَّل بعد تطبيقه). كل صلاحية تحمل `since: N` تذهب إلى migration مرحلتها.
const OUT_BY_PHASE = {
  1: 'supabase/migrations/20261026000004_seed_permissions.sql',
  3: 'supabase/migrations/20261028000001_seed_permissions_phase3.sql',
  4: 'supabase/migrations/20261029000001_seed_permissions_phase4.sql',
  5: 'supabase/migrations/20261031000012_seed_permissions_reports.sql',
  7: 'supabase/migrations/20261031000017_seed_permissions_phase7.sql',
  // منح لاحقة لصلاحية قائمة (grants_since)، لا تُعدَّل ملفات المراحل المطبَّقة
  85: 'supabase/migrations/20261031000020_seed_permissions_d85.sql',
  87: 'supabase/migrations/20261101000002_seed_permissions_d87.sql',
  90: 'supabase/migrations/20261101000006_seed_permissions_4c.sql',
  93: 'supabase/migrations/20261102000001_seed_permissions_d93.sql',
  95: 'supabase/migrations/20261102000006_seed_permissions_d95.sql',
  101: 'supabase/migrations/20261115000002_seed_permissions_d101.sql',
  103: 'supabase/migrations/20261116000001_seed_permissions_d103.sql',
  110: 'supabase/migrations/20261117000002_seed_permissions_d110.sql',
  116: 'supabase/migrations/20261117000020_seed_permissions_d116.sql',
  141: 'supabase/migrations/20261121000101_seed_permissions_d141.sql',
  147: 'supabase/migrations/20261122000101_seed_permissions_d147.sql',
  155: 'supabase/migrations/20261123000302_seed_permissions_d155.sql',
  173: 'supabase/migrations/20261125000501_seed_permissions_d173.sql',
  174: 'supabase/migrations/20261125000702_seed_permissions_d174.sql',
  186: 'supabase/migrations/20261126000501_seed_permissions_d186.sql',
  225: 'supabase/migrations/20261130000602_seed_permissions_d225.sql',
  // D225 م-2 في ملف مستقل: ملف م-0 قد يكون طُبِّق قبلها، والهجرة المطبَّقة لا تُعاد
  225.2: 'supabase/migrations/20261130000702_seed_permissions_d225_m2.sql',
  225.3: 'supabase/migrations/20261130001201_seed_permissions_d225_m3.sql',
  231: 'supabase/migrations/20261201000102_seed_permissions_d231.sql',
  243: 'supabase/migrations/20261202000101_seed_permissions_d243.sql',
  245: 'supabase/migrations/20261203000201_seed_permissions_weekly.sql',
  286: 'supabase/migrations/20261225000101_seed_permissions_course_request.sql',
  289: 'supabase/migrations/20261226000101_seed_permissions_weekly_report.sql',
  291: 'supabase/migrations/20261227000101_seed_permissions_department_reports.sql',
  298: 'supabase/migrations/20261230000101_seed_permissions_whatsapp.sql',
};

// أدوار ترث عمود دور آخر كاملاً (D155): «مدير الأكاديمية» صلاحياته صلاحيات المشرف العام نفسها،
// فلا يُكرَّر عمود له في permissions.yaml. منحته في ملف D155، وما يُمنح للمشرف العام بعدها يلحقه في ملفه.
const INHERITS = { academy_director: { from: 'general_supervisor', since: 155 } };

const ROLES = {
  AD: 'admin', GS: 'general_supervisor', SE: 'secretary', HS: 'hifz_supervisor',
  CS: 'courses_supervisor', AC: 'accountant', CSup: 'center_supervisor',
  T: 'teacher', St: 'student', Gu: 'guardian',
};
const SCOPES = { G: 'global', C: 'center', O: 'circle', S: 'self', K: 'children' };
const QUALIFIERS = { h: 'hifz', c: 'course' };
const SETTING_FOR_STAR = 'allow_supervisor_manage'; // C* (D4)

const q = (s) => (s === null || s === undefined ? 'null' : `'${String(s).replace(/'/g, "''")}'`);

/** "G h" | "C*" | "R G" | "S approved" | "+" | "C" → صف أو null (+ = منحة فردية فقط) */
function parseCell(value) {
  const tokens = String(value).trim().split(/\s+/).filter((t) => t !== 'R'); // R = قراءة، لا أثر على النطاق
  const head = tokens.shift();
  if (head === '+') return null;
  const star = head.endsWith('*');
  const key = star ? head.slice(0, -1) : head;
  const scope = SCOPES[key];
  if (!scope) throw new Error(`نطاق غير معروف: "${value}"`);
  let qualifier = null;
  const conditions = [];
  for (const t of tokens) {
    if (t.startsWith('(')) break; // شرح بين قوسين
    if (QUALIFIERS[t]) qualifier = QUALIFIERS[t];
    else conditions.push(t);
  }
  return { scope, qualifier, condition: conditions.join(' ') || null, requires_setting: star ? SETTING_FOR_STAR : null };
}

const doc = parse(readFileSync(SRC, 'utf8'));
const perms = [];
const rows = [];
const seen = new Set();
for (const p of doc.permissions) {
  if (seen.has(p.code)) throw new Error(`صلاحية مكررة: ${p.code}`);
  seen.add(p.code);
  const since = p.since ?? 1;
  if (!OUT_BY_PHASE[since]) throw new Error(`since غير معروف في ${p.code}: ${since}`);
  perms.push({ code: p.code, module: p.code.split('.')[0], sensitive: !!p.sensitive, since });
  for (const [abbr, role] of Object.entries(ROLES)) {
    if (p[abbr] === undefined) continue;
    const cell = parseCell(p[abbr]);
    if (cell) rows.push({ role, permission: p.code, since: p.grants_since?.[abbr] ?? since, ...cell });
  }
}
for (const [role, { from, since }] of Object.entries(INHERITS)) {
  for (const r of rows.filter((x) => x.role === from)) rows.push({ ...r, role, since: Math.max(since, r.since) });
}
perms.sort((a, b) => a.code.localeCompare(b.code));
rows.sort((a, b) => (a.permission + a.role).localeCompare(b.permission + b.role));

const check = process.argv.includes('--check');
let failed = false;
for (const [phase, out] of Object.entries(OUT_BY_PHASE)) {
  const ps = perms.filter((p) => p.since === Number(phase));
  const rs = rows.filter((r) => r.since === Number(phase));
  if (!ps.length && !rs.length) continue;
  const late = Number(phase) >= 85;
  const title = late ? `منح لاحقة لصلاحيات قائمة (D${phase})` : phase === '1' ? '04: كتالوج الصلاحيات وصلاحيات الأدوار الافتراضية' : `كتالوج الصلاحيات وصلاحيات الأدوار الافتراضية (المرحلة ${phase})`;
  const sql = `-- ${title}
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: ${SRC} ***
-- التوليد: node scripts/gen-permissions.mjs

${ps.length ? `insert into public.permissions (code, module, sensitive) values
${ps.map((p) => `  (${q(p.code)}, ${q(p.module)}, ${p.sensitive})`).join(',\n')};

` : ''}${late ? `-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
${rs.map((r) => `  (${q(r.role)}, ${q(r.permission)})`).join(',\n')});

` : ''}insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
${rs.map((r) => `  (${q(r.role)}, ${q(r.permission)}, ${q(r.scope)}, ${q(r.qualifier)}, ${q(r.condition)}, ${q(r.requires_setting)})`).join(',\n')};
`;
  if (check) {
    if (!existsSync(out) || readFileSync(out, 'utf8') !== sql) {
      console.error(`${out} قديم. شغّل: node scripts/gen-permissions.mjs`);
      failed = true;
    } else console.log(`OK ${out}: ${ps.length} صلاحية، ${rs.length} صفاً`);
  } else {
    writeFileSync(out, sql);
    console.log(`كُتب ${out}: ${ps.length} صلاحية، ${rs.length} صفاً`);
  }
}
if (failed) process.exit(1);
