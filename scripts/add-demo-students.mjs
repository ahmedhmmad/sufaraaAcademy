// يضيف طلاباً تجريبيين لكل مركز (ويسجّلهم في حلقات المركز): اسم «طالب تجريبي N» واسم دخول StdN وكلمة مرور موحَّدة.
//   node --env-file=apps/web/.env.local scripts/add-demo-students.mjs <كلمة-المرور> [عدد-لكل-مركز=3]
import { createRequire } from 'node:module';

const require = createRequire(new URL('../apps/web/package.json', import.meta.url));
const { createClient } = require('@supabase/supabase-js');

const [password, perCenterArg] = process.argv.slice(2);
if (!password) throw new Error('الاستخدام: add-demo-students.mjs <كلمة-المرور> [عدد-لكل-مركز]');
const perCenter = Number(perCenterArg ?? 3);
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
const domain = process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
if (!url || !key) throw new Error('يلزم NEXT_PUBLIC_SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY');
const s = createClient(url, key, { auth: { persistSession: false } });
const must = (r, what) => {
  if (r.error) throw new Error(`${what}: ${r.error.message}`);
  return r.data;
};
const day = (offset = 0) => new Date(Date.now() + offset * 86_400_000).toISOString().slice(0, 10);

const centers = must(await s.from('centers').select('id, name').eq('active', true).order('name'), 'centers');
const circles = must(await s.from('circles').select('id, center_id, name, type, gender').eq('active', true).order('type').order('name'), 'circles');
const used = must(await s.from('profiles').select('username').like('username', 'std%'), 'usernames').map((r) => r.username.toLowerCase());
let n = 0;
const out = [];
for (const c of centers) {
  const list = circles.filter((x) => x.center_id === c.id);
  if (!list.length) continue;
  for (let k = 0; k < perCenter; k += 1) {
    do n += 1;
    while (used.includes(`std${n}`));
    const username = `std${n}`;
    const circle = list[k % list.length];
    const gender = circle.gender === 'f' ? 'f' : 'm';
    const created = await s.auth.admin.createUser({ email: `${username}@users.${domain}`, password, email_confirm: true });
    if (created.error) throw new Error(`${username}: ${created.error.message}`);
    const id = created.data.user.id;
    must(await s.from('profiles').insert({ id, full_name: `طالب تجريبي ${n}`, username, account_kind: 'student', gender, must_change_password: false }), `profile ${username}`);
    const st = must(await s.from('students').insert({ profile_id: id, home_center_id: c.id, joined_at: day(-30) }).select('id').single(), `student ${username}`);
    must(await s.from('enrollments').insert({ student_id: st.id, circle_id: circle.id, start_date: day(-30) }), `enrollment ${username}`);
    out.push(`${username}\tطالب تجريبي ${n}\t${c.name}\t${circle.name}`);
  }
}
console.log(out.join('\n'));
console.log(`تم: ${out.length} طالباً.`);
