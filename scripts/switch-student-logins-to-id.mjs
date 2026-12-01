// تحويل جماعي لاسم دخول الطلاب القائمين الذين لهم رقم هوية محفوظ إلى رقم هويتهم (D238، يمدّ D183 لمن أُضيفت هويته لاحقاً).
//   node --env-file=<web.env> --env-file=/etc/sufaraa/pii.env scripts/switch-student-logins-to-id.mjs <actor-uuid> [--apply]
// بلا --apply: قراءة فقط. لا يمسّ كلمة المرور ولا الجلسات، ولا «بيانات ناقصة» (مسارهم D228)، ولا من اسمه هو الرقم.
// المتعارض مع حساب آخر (اسم محجوز) يُعرض ولا يُغيَّر. التقرير بلا أرقام هوية كاملة (آخر 4 فقط). وإعادته آمنة.
// النسخة الاحتياطية قبل --apply (CLAUDE.md/deploy)، والتنفيذ بالدالة نفسها (admin_switch_student_login) فيُدقَّق كل تغيير.
import { createRequire } from 'node:module';
import { decryptPii, lastFour, normalizeNationalId } from './lib/pii.mjs';

const { createClient } = createRequire(new URL('../apps/web/package.json', import.meta.url))('@supabase/supabase-js');
const actor = process.argv[2];
const apply = process.argv.includes('--apply');
if (!actor || !/^[0-9a-f-]{36}$/.test(actor)) throw new Error('الاستخدام: switch-student-logins-to-id.mjs <actor-uuid> [--apply]');
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
const domain = process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
if (!url || !key) throw new Error('يلزم NEXT_PUBLIC_SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY');
const db = createClient(url, key, { auth: { persistSession: false } });

// كما nationalIdToUsername في apps/web/lib/identity.ts (الهوية المطبَّعة أحرف كبيرة وأرقام، فتصير صغيرة)
const toUsername = (id) => {
  const v = id.toLowerCase();
  return /^[a-z0-9._]{4,30}$/.test(v) && !v.startsWith('tel.') && !v.startsWith('tmp.') ? v : null;
};

const profiles = [];
for (let from = 0; ; from += 500) {
  const { data, error } = await db.from('profiles').select('id, username, national_id_enc').eq('account_kind', 'student').not('national_id_enc', 'is', null).order('id').range(from, from + 499);
  if (error) throw new Error(error.message);
  profiles.push(...data);
  if (data.length < 500) break;
}
// «بيانات ناقصة»: الجدولان بينهما أكثر من علاقة، فيُقرأ كل منهما وحده
const pendingIds = new Set();
for (let from = 0; ; from += 1000) {
  const { data, error } = await db.from('students').select('profile_id').eq('pending_identity', true).order('profile_id').range(from, from + 999);
  if (error) throw new Error(error.message);
  for (const r of data) pendingIds.add(r.profile_id);
  if (data.length < 1000) break;
}
const allNames = new Map();
for (let from = 0; ; from += 1000) {
  const { data, error } = await db.from('profiles').select('id, username').not('username', 'is', null).order('id').range(from, from + 999);
  if (error) throw new Error(error.message);
  for (const r of data) allNames.set(r.username, r.id);
  if (data.length < 1000) break;
}

const out = { apply, candidates: profiles.length, switched: 0, already: 0, pending_skipped: 0, taken: [], invalid: [], failed: [] };
for (const p of profiles) {
  if (pendingIds.has(p.id)) { out.pending_skipped++; continue; }
  let nid;
  try {
    nid = normalizeNationalId(decryptPii(Buffer.from(p.national_id_enc.slice(2), 'hex').toString('utf8')));
  } catch {
    out.invalid.push({ id: p.id, reason: 'unreadable' });
    continue;
  }
  const username = nid && toUsername(nid);
  if (!username) { out.invalid.push({ id: p.id, last4: nid ? lastFour(nid) : null }); continue; }
  if (p.username === username) { out.already++; continue; }
  const holder = allNames.get(username);
  if (holder && holder !== p.id) { out.taken.push({ id: p.id, last4: lastFour(nid), held_by: holder }); continue; }
  if (!apply) { out.switched++; continue; }

  // 1) بريد Auth إن كان اصطناعياً (يتبع اسم المستخدم)، 2) القاعدة، وإن فشلت يعود البريد
  const cur = await db.auth.admin.getUserById(p.id);
  const oldEmail = cur.data?.user?.email ?? '';
  const follows = oldEmail.endsWith(`@users.${domain}`);
  if (follows) {
    const u = await db.auth.admin.updateUserById(p.id, { email: `${username}@users.${domain}`, email_confirm: true });
    if (u.error) { out.failed.push({ id: p.id, stage: 'auth', message: u.error.message }); continue; }
  }
  const r = await db.rpc('admin_switch_student_login', { p_actor: actor, p_person: p.id, p_username: username });
  if (r.error) {
    if (follows) await db.auth.admin.updateUserById(p.id, { email: oldEmail, email_confirm: true }).catch(() => {});
    out.failed.push({ id: p.id, stage: 'db', message: r.error.message });
    continue;
  }
  allNames.delete(p.username);
  allNames.set(username, p.id);
  out.switched++;
}
console.log(JSON.stringify(out, null, 1));
