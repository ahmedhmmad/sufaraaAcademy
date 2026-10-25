// يولّد migration كتالوج الصلاحيات من docs/spec/permissions.yaml (المصدر الوحيد للمصفوفة).
//   node scripts/gen-permissions.mjs          يكتب الملف
//   node scripts/gen-permissions.mjs --check  يفشل إذا كان الملف المولَّد قديماً (للـ CI)
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { parse } from 'yaml';

const SRC = 'docs/spec/permissions.yaml';
const OUT = 'supabase/migrations/20261026000004_seed_permissions.sql';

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
  perms.push({ code: p.code, module: p.code.split('.')[0], sensitive: !!p.sensitive });
  for (const [abbr, role] of Object.entries(ROLES)) {
    if (p[abbr] === undefined) continue;
    const cell = parseCell(p[abbr]);
    if (cell) rows.push({ role, permission: p.code, ...cell });
  }
}
perms.sort((a, b) => a.code.localeCompare(b.code));
rows.sort((a, b) => (a.permission + a.role).localeCompare(b.permission + b.role));

const sql = `-- 04: كتالوج الصلاحيات وصلاحيات الأدوار الافتراضية
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: ${SRC} ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
${perms.map((p) => `  (${q(p.code)}, ${q(p.module)}, ${p.sensitive})`).join(',\n')};

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
${rows.map((r) => `  (${q(r.role)}, ${q(r.permission)}, ${q(r.scope)}, ${q(r.qualifier)}, ${q(r.condition)}, ${q(r.requires_setting)})`).join(',\n')};
`;

if (process.argv.includes('--check')) {
  if (!existsSync(OUT) || readFileSync(OUT, 'utf8') !== sql) {
    console.error(`${OUT} قديم. شغّل: node scripts/gen-permissions.mjs`);
    process.exit(1);
  }
  console.log(`OK: ${perms.length} صلاحية، ${rows.length} صفاً`);
} else {
  writeFileSync(OUT, sql);
  console.log(`كُتب ${OUT}: ${perms.length} صلاحية، ${rows.length} صفاً`);
}
