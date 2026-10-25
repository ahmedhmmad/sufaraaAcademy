// إنشاء أول مدير للنظام (لا يوجد تسجيل ذاتي، ولا مدير يُنشئه).
//   NEXT_PUBLIC_SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... \
//   node scripts/bootstrap-admin.mjs --email admin@example.org --name "مدير النظام"
// يطبع كلمة مرور مؤقتة مرة واحدة، ويُلزم بتغييرها عند أول دخول. MFA يُسجَّل عند أول دخول.
// يرفض العمل إن وُجد مدير (إلا بـ --force). يجب تشغيله على جهاز المسؤول وبمفتاح service_role يضعه بنفسه.
import { randomInt } from 'node:crypto';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../apps/web/package.json', import.meta.url));
const { createClient } = require('@supabase/supabase-js');

const args = process.argv.slice(2);
const flag = (name) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};
const email = flag('email')?.trim().toLowerCase();
const name = flag('name')?.trim();
const force = args.includes('--force');

if (!email || !name || !email.includes('@')) {
  console.error('الاستخدام: node scripts/bootstrap-admin.mjs --email admin@example.org --name "الاسم"');
  process.exit(2);
}
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!url || !key) {
  console.error('يلزم NEXT_PUBLIC_SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY في البيئة');
  process.exit(2);
}

const admin = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });

const existing = await admin.from('user_global_roles').select('user_id', { count: 'exact', head: true }).eq('role', 'admin');
if (existing.error) {
  console.error('تعذر فحص المديرين الحاليين:', existing.error.message);
  process.exit(1);
}
if ((existing.count ?? 0) > 0 && !force) {
  console.error(`يوجد ${existing.count} مدير بالفعل. استخدم لوحة الإدارة، أو --force إن كنت متأكداً.`);
  process.exit(1);
}

const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
const password = Array.from({ length: 16 }, () => alphabet[randomInt(alphabet.length)]).join('');

const created = await admin.auth.admin.createUser({
  email,
  password,
  email_confirm: true,
  app_metadata: { bootstrap: true },
});
if (created.error) {
  console.error('تعذر إنشاء حساب Auth:', created.error.message);
  process.exit(1);
}
const id = created.data.user.id;

const profile = await admin.from('profiles').insert({
  id,
  full_name: name,
  email,
  account_kind: 'staff',
  must_change_password: true,
});
const role = profile.error ? profile : await admin.from('user_global_roles').insert({ user_id: id, role: 'admin', granted_by: id });
if (profile.error || role.error) {
  await admin.auth.admin.deleteUser(id); // لا نترك حساب Auth بلا ملف
  console.error('تعذر إنشاء الملف أو الدور:', (profile.error ?? role.error).message);
  process.exit(1);
}

console.log(`أُنشئ المدير: ${email}`);
console.log(`كلمة المرور المؤقتة (تظهر الآن مرة واحدة): ${password}`);
console.log('سجّل الدخول، غيّر كلمة المرور، ثم فعّل التحقق بخطوتين.');
