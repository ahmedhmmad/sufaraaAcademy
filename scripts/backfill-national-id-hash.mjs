// ملء بصمة منع التكرار لأرقام الهوية القائمة (D148، spec/61). يُشغَّل على الخادم مع النشر، وإعادته آمنة.
//   node --env-file=<web.env> --env-file=/etc/sufaraa/pii.env scripts/backfill-national-id-hash.mjs [--apply]
// بلا --apply يعدّ فقط. لا يطبع رقماً ولا اسماً: المكرر القائم يُعرض بمعرّف الحساب ولا يُغيَّر.
import { createRequire } from 'node:module';
import { decryptPii, hashNationalId } from './lib/pii.mjs';

const { createClient } = createRequire(new URL('../apps/web/package.json', import.meta.url))('@supabase/supabase-js');
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!url || !key) throw new Error('يلزم NEXT_PUBLIC_SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY');
const apply = process.argv.includes('--apply');
const db = createClient(url, key, { auth: { persistSession: false } });

const rows = [];
for (let from = 0; ; from += 500) {
  const { data, error } = await db.from('profiles').select('id, account_kind, national_id_enc, national_id_hash').not('national_id_enc', 'is', null).order('id').range(from, from + 499);
  if (error) throw new Error(error.message);
  rows.push(...data);
  if (data.length < 500) break;
}
const owner = new Map(rows.filter((r) => r.national_id_hash).map((r) => [r.account_kind + r.national_id_hash, r.id]));
let filled = 0;
const dup = [];
const bad = [];
for (const r of rows.filter((x) => !x.national_id_hash)) {
  let hash;
  try {
    hash = hashNationalId(decryptPii(Buffer.from(r.national_id_enc.slice(2), 'hex').toString('utf8')));
  } catch {
    bad.push(r.id);
    continue;
  }
  if (owner.has(r.account_kind + hash)) {
    dup.push([r.id, owner.get(r.account_kind + hash)]);
    continue;
  }
  if (apply) {
    const { error } = await db.from('profiles').update({ national_id_hash: hash }).eq('id', r.id);
    if (error) throw new Error(error.message);
  }
  owner.set(r.account_kind + hash, r.id);
  filled++;
}
console.log(JSON.stringify({ apply, total: rows.length, filled, duplicates: dup, unreadable: bad }, null, 1));
