// التحويل لمرة واحدة (D82، spec/19 ب5): أرقام الهوية النصية القائمة ← مشفرة (profiles.national_id_enc وآخر أربع).
// بلا اعتماديات (fetch و node:crypto فقط) ليعمل على الخادم مباشرة. يُشغَّل عبر deploy/encrypt-national-ids.sh (يحمّل الأسرار).
//   node scripts/encrypt-national-ids.mjs            يعرض ما سيُحوَّل دون كتابة
//   node scripts/encrypt-national-ids.mjs --apply    يحوّل
// المتغيرات: SUPABASE_INTERNAL_URL (أو NEXT_PUBLIC_SUPABASE_URL)، SUPABASE_SERVICE_ROLE_KEY، PII_ENCRYPTION_KEY.
import { decryptPii, encryptPii, lastFour, normalizeNationalId } from './lib/pii.mjs';

const url = process.env.SUPABASE_INTERNAL_URL || process.env.NEXT_PUBLIC_SUPABASE_URL || process.env.POSTGREST_URL;
const sk = process.env.SUPABASE_SERVICE_ROLE_KEY;
const apply = process.argv.includes('--apply');
if (!url || !sk) throw new Error('يلزم SUPABASE_INTERNAL_URL و SUPABASE_SERVICE_ROLE_KEY');
// عبر بوابة الخادم: <url>/rest/v1. و POSTGREST_URL لاتصال مباشر بـ PostgREST (الاختبار)
const rest = process.env.POSTGREST_URL || `${url}/rest/v1`;
encryptPii('selftest'); // يفشل فوراً إن لم يُضبط المفتاح

async function rpc(fn, args = {}) {
  const res = await fetch(`${rest}/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: sk, authorization: `Bearer ${sk}`, 'content-type': 'application/json' },
    body: JSON.stringify(args),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${fn}: ${res.status} ${text}`);
  return text ? JSON.parse(text) : null;
}

const rows = await rpc('admin_legacy_national_ids');
console.log(`أرقام غير مشفرة: ${rows.length} (${rows.filter((r) => r.kind === 'staff').length} طاقم، ${rows.filter((r) => r.kind === 'student').length} طالب)`);
let done = 0;
const skipped = [];
for (const r of rows) {
  let id;
  try {
    id = normalizeNationalId(r.national_id);
  } catch {
    skipped.push({ person: r.person, kind: r.kind, reason: 'قيمة غير صالحة (فيها رموز أو أقصر من 4)' });
    continue;
  }
  if (!id) {
    skipped.push({ person: r.person, kind: r.kind, reason: 'قيمة فارغة' });
    continue;
  }
  const token = encryptPii(id);
  if (decryptPii(token) !== id) throw new Error(`فشل التحقق الذاتي للتشفير (${r.person})`);
  if (apply) {
    await rpc('admin_migrate_national_id', { p_person: r.person, p_token: token, p_last4: lastFour(id) });
  }
  done++;
}
console.log(apply ? `حُوِّل: ${done}` : `سيُحوَّل: ${done} (أعد التشغيل بـ --apply للتنفيذ)`);
if (skipped.length) {
  console.log(`لم يُحوَّل (يُصحَّح يدوياً من ملف الشخص بإدخال الرقم الصحيح): ${skipped.length}`);
  for (const s of skipped) console.log(`  ${s.kind} ${s.person}: ${s.reason}`);
}
if (apply) {
  const left = await rpc('admin_legacy_national_ids');
  console.log(`المتبقي غير مشفر: ${left.length}`);
  process.exit(left.length === skipped.length ? 0 : 1);
}
