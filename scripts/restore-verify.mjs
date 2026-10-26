// التحقق بعد الاستعادة أو الانتقال إلى VPS (docs/ops/vps-migration.md §5). يفشل (exit 1) عند أي اختلاف.
//
//   EXPECTED_DIR=مجلد   فيه catalog.json و rows.json من النسخة (يكتبه restore.sh عند ضبط EXPECTED_DIR)
//   الهدف:  TARGET_DB_CONTAINER=اسم (مع CONTAINER_RT و CONTAINER_CONNECTION)   أو  TARGET_DB_URL مع psql على المضيف
//   وظيفي (اختياري):  TARGET_API_URL و TARGET_ANON_KEY و VERIFY_EMAIL و VERIFY_PASSWORD
//   node scripts/restore-verify.mjs
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const env = process.env;
const expectedDir = env.EXPECTED_DIR;
if (!expectedDir) {
  console.error('يلزم EXPECTED_DIR (مجلد catalog.json و rows.json من النسخة)');
  process.exit(2);
}

let failures = 0;
const pass = (m) => console.log(`  PASS  ${m}`);
const fail = (m, detail) => {
  failures++;
  console.log(`  FAIL  ${m}`);
  if (detail) console.log(detail.split('\n').map((l) => `        ${l}`).join('\n'));
};
const section = (t) => console.log(`\n${t}`);

function psql(sqlFile, args = ['-At']) {
  const input = readFileSync(sqlFile, 'utf8');
  return psqlText(input, args);
}
function psqlText(input, args = ['-At']) {
  let cmd;
  let cmdArgs;
  if (env.TARGET_DB_CONTAINER) {
    cmd = env.CONTAINER_RT ?? 'podman';
    cmdArgs = [
      ...(env.CONTAINER_CONNECTION ? ['--connection', env.CONTAINER_CONNECTION] : []),
      'exec', '-i', env.TARGET_DB_CONTAINER, 'psql', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', ...args,
    ];
  } else if (env.TARGET_DB_URL) {
    cmd = 'psql';
    cmdArgs = [env.TARGET_DB_URL, '-v', 'ON_ERROR_STOP=1', ...args];
  } else {
    console.error('يلزم TARGET_DB_CONTAINER أو TARGET_DB_URL');
    process.exit(2);
  }
  const r = spawnSync(cmd, cmdArgs, { input, encoding: 'utf8', env: { ...env, MSYS_NO_PATHCONV: '1' }, maxBuffer: 256 * 1024 * 1024 });
  if (r.status !== 0) throw new Error(`psql فشل: ${r.stderr || r.error}`);
  return r.stdout.trim();
}

/** فرق بين لقطتين: الأقسام المختلفة وأمثلة من العناصر المختلفة. */
function diffSections(expected, actual) {
  const out = [];
  for (const key of new Set([...Object.keys(expected), ...Object.keys(actual)])) {
    const a = JSON.stringify(expected[key]);
    const b = JSON.stringify(actual[key]);
    if (a === b) continue;
    const ea = new Map((expected[key] ?? []).map((x) => [JSON.stringify(x), x]));
    const eb = new Map((actual[key] ?? []).map((x) => [JSON.stringify(x), x]));
    const missing = [...ea.keys()].filter((k) => !eb.has(k));
    const extra = [...eb.keys()].filter((k) => !ea.has(k));
    out.push({ key, missing: missing.slice(0, 3), extra: extra.slice(0, 3), nMissing: missing.length, nExtra: extra.length });
  }
  return out;
}

// ---------- أ. البنية ----------
section('أ. البنية (catalog)');
try {
  const expected = JSON.parse(readFileSync(join(expectedDir, 'catalog.json'), 'utf8'));
  const actual = JSON.parse(psql(new URL('./catalog-snapshot.sql', import.meta.url)));
  const diffs = diffSections(expected, actual);
  const keys = Object.keys(expected);
  if (diffs.length === 0) pass(`${keys.length} قسماً متطابقاً (أعمدة، قيود، فهارس، دوال، triggers، RLS، سياسات، امتيازات، إضافات، أدوار)`);
  for (const d of diffs) {
    fail(`القسم ${d.key}: ناقص ${d.nMissing}، زائد ${d.nExtra}`,
      [...d.missing.map((m) => `- متوقع: ${m.slice(0, 220)}`), ...d.extra.map((m) => `+ موجود: ${m.slice(0, 220)}`)].join('\n'));
  }
} catch (e) {
  fail('تعذر مقارنة البنية', String(e.message));
}

// ---------- ب. البيانات ----------
section('ب. البيانات (عدد الصفوف و md5 لكل جدول)');
try {
  const expected = JSON.parse(readFileSync(join(expectedDir, 'rows.json'), 'utf8'));
  const actual = JSON.parse(psql(new URL('./row-checksums.sql', import.meta.url)));
  const bad = [];
  for (const t of Object.keys(expected)) {
    if (!actual[t]) bad.push(`${t}: غير موجود في الهدف`);
    else if (actual[t].count !== expected[t].count) bad.push(`${t}: العدد ${actual[t].count} بدل ${expected[t].count}`);
    else if (actual[t].md5 !== expected[t].md5) bad.push(`${t}: المحتوى مختلف (md5)`);
  }
  for (const t of Object.keys(actual)) if (!expected[t]) bad.push(`${t}: زائد في الهدف`);
  if (bad.length === 0) pass(`${Object.keys(expected).length} جدولاً متطابقاً عدداً ومحتوى`);
  else fail(`${bad.length} جدول مختلف`, bad.slice(0, 15).join('\n'));
} catch (e) {
  fail('تعذر مقارنة البيانات', String(e.message));
}

// ---------- ج. التدقيق ----------
section('ج. سلسلة التدقيق');
try {
  const bad = psqlText('select coalesce(audit.verify_chain()::text, \'ok\');');
  if (bad === 'ok') pass('سلسلة الهاش سليمة في الهدف');
  else fail(`السلسلة مكسورة عند الصف ${bad}`);
} catch (e) {
  fail('تعذر فحص السلسلة', String(e.message));
}

// ---------- د. المصادقة والوظائف (اختياري) ----------
section('د. وظيفي عبر Auth و PostgREST (إن ضُبطت المتغيرات)');
if (env.TARGET_API_URL && env.TARGET_ANON_KEY && env.VERIFY_EMAIL && env.VERIFY_PASSWORD) {
  const headers = { apikey: env.TARGET_ANON_KEY, 'content-type': 'application/json' };
  try {
    const ok = await fetch(`${env.TARGET_API_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST', headers, body: JSON.stringify({ email: env.VERIFY_EMAIL, password: env.VERIFY_PASSWORD }),
    });
    const session = await ok.json();
    if (ok.status === 200 && session.access_token) pass('الدخول بكلمة المرور القديمة يعمل (bcrypt انتقل مع auth.users)');
    else fail(`الدخول بكلمة المرور القديمة فشل: ${ok.status}`, JSON.stringify(session).slice(0, 200));

    const bad = await fetch(`${env.TARGET_API_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST', headers, body: JSON.stringify({ email: env.VERIFY_EMAIL, password: `${env.VERIFY_PASSWORD}-x` }),
    });
    if (bad.status === 400 || bad.status === 422) pass('كلمة مرور خاطئة تُرفض');
    else fail(`كلمة مرور خاطئة لم تُرفض: ${bad.status}`);

    if (session.access_token) {
      const me = await fetch(`${env.TARGET_API_URL}/rest/v1/rpc/me`, {
        method: 'POST', headers: { ...headers, authorization: `Bearer ${session.access_token}` }, body: '{}',
      });
      const body = await me.json();
      if (me.status === 200 && Array.isArray(body.global_roles)) pass(`me() يعمل عبر PostgREST (الأدوار: ${body.global_roles.join(',') || 'لا شيء'})`);
      else fail(`me() فشل: ${me.status}`, JSON.stringify(body).slice(0, 200));

      const anon = await fetch(`${env.TARGET_API_URL}/rest/v1/profiles?select=id`, { headers });
      if (anon.status === 401 || anon.status === 403 || (anon.status === 200 && (await anon.json()).length === 0))
        pass('anon لا يقرأ الجداول في الهدف');
      else fail(`anon يصل إلى الجداول: ${anon.status}`);
    }
  } catch (e) {
    fail('تعذر الاتصال بـ API الهدف', String(e.message));
  }
} else {
  console.log('  (تخطّى: اضبط TARGET_API_URL و TARGET_ANON_KEY و VERIFY_EMAIL و VERIFY_PASSWORD)');
}

console.log(`\n${failures === 0 ? 'النتيجة: نجح كل شيء' : `النتيجة: ${failures} إخفاق`}`);
process.exit(failures === 0 ? 0 : 1);
