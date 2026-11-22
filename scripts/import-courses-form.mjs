// استيراد نموذج الدورات (Excel) إلى النظام: المراكز والحلقات/الدورات وحسابات المعلمين وبياناتهم.
//   node --env-file=apps/web/.env.local scripts/import-courses-form.mjs <ملف.xlsx> <ملف-بيانات-الدخول.csv>
// يتطلب قاعدة فارغة من الحلقات (استخدم scripts/reset-operational-data.sql أولاً). لا يحمل أي بيانات في المستودع: الملف يُقرأ وقت التشغيل.
// يُنشئ لكل معلم (بحسب رقم هويته) حساباً باسم دخول tchNN وكلمة مؤقتة عشوائية تُكتب في ملف CSV، ويجبره على تغييرها.
import { randomBytes } from 'node:crypto';
import { createRequire } from 'node:module';
import { writeFileSync } from 'node:fs';

const require = createRequire(new URL('../apps/web/package.json', import.meta.url));
const { createClient } = require('@supabase/supabase-js');
import { encryptPii, hashNationalId, lastFour, normalizeNationalId, toByteaHex } from './lib/pii.mjs';
const ExcelJS = require('exceljs');

const [file, outCsv] = process.argv.slice(2);
if (!file || !outCsv) throw new Error('الاستخدام: import-courses-form.mjs <ملف.xlsx> <بيانات-الدخول.csv>');
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
const domain = process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
if (!url || !key) throw new Error('يلزم NEXT_PUBLIC_SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY');
const s = createClient(url, key, { auth: { persistSession: false } });

/** أعمدة رقم الهوية في profiles: مشفر وآخر أربع (D82). قيمة غير صالحة تُتجاهل مع تنبيه. */
function nidColumns(raw) {
  if (!raw) return {};
  let id;
  try {
    id = normalizeNationalId(raw);
  } catch {
    console.warn(`تنبيه: رقم هوية غير صالح أُهمل (${String(raw).slice(-4)})`);
    return {};
  }
  if (!id) return {};
  return { national_id_enc: toByteaHex(encryptPii(id)), national_id_last4: lastFour(id), national_id_hash: hashNationalId(id) };
}
const must = (r, what) => {
  if (r.error) throw new Error(`${what}: ${r.error.message}`);
  return r.data;
};

// ------------------------------------------------------------ أدوات النص
const digits = (t) => String(t).replace(/[٠-٩]/g, (c) => c.charCodeAt(0) - 0x660).replace(/[۰-۹]/g, (c) => c.charCodeAt(0) - 0x6f0);
const clean = (t) => digits(t ?? '').replace(/[‎‏‪-‮]/g, '').replace(/\s+/g, ' ').trim();
const norm = (t) =>
  clean(t)
    .replace(/[ً-ٰٟـ]/g, '')
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/ة/g, 'ه')
    .replace(/ى/g, 'ي');
const cellText = (v) => {
  if (v == null) return '';
  if (typeof v === 'object') return clean(v.text ?? v.result ?? (v.richText ? v.richText.map((x) => x.text).join('') : ''));
  return clean(v);
};

// ------------------------------------------------------------ المراكز (توحيد صيغ الأسماء في الملف)
const CENTERS = {
  R: { name: 'مدرسة الركيزة الثالثة', code: 'RKZ3', country_code: 'EG', currency: 'EGP', timezone: 'Africa/Cairo', money: 'جنيه' },
  F: { name: 'مركز فاطمة الزهراء أم الدرداء', code: 'FATIMA', country_code: 'PS', currency: 'ILS', timezone: 'Asia/Gaza', money: 'شيكل' },
  A: { name: 'مركز أبو الدرداء', code: 'ABUDARDA', country_code: 'PS', currency: 'ILS', timezone: 'Asia/Gaza', money: 'شيكل' },
  U: { name: 'مركز أم الدرداء', code: 'UMDARDA', country_code: 'PS', currency: 'ILS', timezone: 'Asia/Gaza', money: 'شيكل' },
};
function centerKey(raw) {
  const t = norm(raw);
  if (t.includes('ركيزه')) return 'R';
  if (t.includes('فاطمه')) return 'F';
  if (t.includes('ابو الدرداء')) return 'A';
  if (t.includes('الدرداء')) return 'U';
  return null;
}

// ------------------------------------------------------------ الأيام (isodow: الاثنين 1 ... الأحد 7)
const DAYS = [['سبت', 6], ['احد', 7], ['اثنين', 1], ['ثلاثاء', 2], ['اربعاء', 3], ['خميس', 4], ['جمعه', 5]];
const ALL = [1, 2, 3, 4, 5, 6, 7];
function weekdays(text) {
  const t = norm(text);
  const found = (frag) => DAYS.filter(([n]) => frag.includes(n)).map(([, d]) => d);
  if (t.includes('عدا')) {
    const ex = found(t.slice(t.indexOf('عدا')));
    return ALL.filter((d) => !ex.includes(d));
  }
  const range = t.match(/من (?:ال)?(\S+) (?:الي|ال|ل|لل) ?(?:ال)?(\S+)/);
  if (range) {
    const a = DAYS.findIndex(([n]) => range[1].includes(n));
    const b = DAYS.findIndex(([n]) => range[2].includes(n));
    if (a >= 0 && b >= 0) {
      const out = [];
      for (let i = a; ; i = (i + 1) % 7) {
        out.push(DAYS[i][1]);
        if (i === b) break;
      }
      return out;
    }
  }
  if (t.includes('يومي')) return ALL.filter((d) => d !== 5);
  const list = found(t);
  return list.length ? list : ALL.filter((d) => d !== 5);
}

// ------------------------------------------------------------ قراءة الملف
const wb = new ExcelJS.Workbook();
await wb.xlsx.readFile(file);
const ws = wb.worksheets[0];
const head = ws.getRow(1).values.slice(1).map(cellText);
const col = (prefix) => {
  const i = head.findIndex((h) => norm(h).startsWith(norm(prefix)));
  if (i < 0) throw new Error(`عمود غير موجود: ${prefix}`);
  return i + 1;
};
const C = {
  center: col('اسم المركز'), circle: col('اسم الحلقة'), teacher: col('اسم المحفظ'), gender: col('حلقة (طلاب'), mode: col('طريقة الحلقة'),
  place: col('مكان الحلقة'), count: col('عدد الطلاب'), curriculum: col('منهج الحلقة'), days: col('أيام انعقاد'), time: col('وقت الحلقة'),
  age: col('المرحلة العمرية'), supervisor: col('المشرف'), nid: col('رقم الهوية'), phone: col('رقم الجوال'), marital: col('الحالة الاجتماعية'),
  residence: col('مكان الإقامة'), qualification: col('المؤهل'), ijaza: col('دورات الأحكام'), memorized: col('عدد الأجزاء'),
  muthbit: col('هل المحفظ'), reward: col('قيمة المكافأة'),
};
const rows = [];
ws.eachRow((row, i) => {
  if (i === 1) return;
  const g = (c) => cellText(row.getCell(c).value);
  if (!g(C.center) || !g(C.circle)) return;
  rows.push({
    ck: centerKey(g(C.center)), circle: g(C.circle).replace(/[.\s]+$/, ''), teacher: g(C.teacher).replace(/[.\s]+$/, ''),
    gender: (() => { const t = norm(g(C.gender)); const m = t.includes('طلاب'); const f = t.includes('طالبات'); return m && f ? 'mixed' : f ? 'f' : m ? 'm' : 'mixed'; })(),
    modeRaw: norm(g(C.mode)), place: g(C.place), count: g(C.count), curriculum: g(C.curriculum), days: g(C.days), time: g(C.time), age: g(C.age),
    supervisor: g(C.supervisor), nid: g(C.nid).replace(/\D/g, ''), phone: g(C.phone), marital: g(C.marital), residence: g(C.residence),
    qualification: g(C.qualification), ijaza: g(C.ijaza), memorized: g(C.memorized), muthbit: norm(g(C.muthbit)), reward: g(C.reward),
  });
});
for (const r of rows) if (!r.ck) throw new Error(`مركز غير معروف في الصف: ${r.circle}`);

const has = (t, f) => norm(t).includes(norm(f));
const capacityOf = (t) => {
  const ints = (t.match(/\d+/g) ?? []).map(Number);
  if (ints.length === 1 && ints[0] >= 1 && ints[0] <= 500) return ints[0];
  if (ints.length === 2 && t.length <= 12 && Math.max(...ints) <= 500) return Math.max(...ints);
  return null;
};
function phoneOf(raw, cc) {
  let d = clean(raw).replace(/\D/g, '');
  if (!d) return null;
  if (d.startsWith('00')) d = d.slice(2);
  else if (d.startsWith('0')) d = (cc === 'EG' ? '20' : '970') + d.slice(1);
  d = `+${d.replace(/^(970|972)0/, '$1')}`;
  return /^\+[1-9][0-9]{6,14}$/.test(d) ? d : null;
}

if (process.env.DRY_RUN) {
  for (const r of rows) {
    console.log([CENTERS[r.ck].name, r.circle, r.teacher, r.gender,
      has(r.curriculum, 'تحفيظ') || has(r.curriculum, 'تثبيت') ? 'hifz' : 'course', has(r.modeRaw, 'الكترون') ? (has(r.modeRaw, 'وجاهي') ? 'hybrid' : 'online') : 'in_person',
      'cap=' + capacityOf(r.count), 'days=' + weekdays(r.days).sort().join(''), 'tel=' + phoneOf(r.phone, CENTERS[r.ck].country_code), 'id=' + r.nid].join(' | '));
  }
  console.log('معلمون فريدون:', new Set(rows.map((r) => r.nid || norm(r.teacher))).size);
  process.exit(0);
}

// ------------------------------------------------------------ قاعدة فارغة؟
const existing = must(await s.from('circles').select('id', { count: 'exact', head: false }).limit(1), 'circles');
if (existing.length) throw new Error('توجد حلقات في القاعدة. شغّل scripts/reset-operational-data.sql أولاً.');

// ------------------------------------------------------------ المراكز
const day = (offset = 0) => new Date(Date.now() + offset * 86_400_000).toISOString().slice(0, 10);
const usedKeys = [...new Set(rows.map((r) => r.ck))];
const centerRows = must(
  await s.from('centers').insert(usedKeys.map((k) => ({ name: CENTERS[k].name, code: CENTERS[k].code, country_code: CENTERS[k].country_code, currency: CENTERS[k].currency, timezone: CENTERS[k].timezone, settings: {} }))).select('id, code'),
  'centers',
);
const centerId = Object.fromEntries(usedKeys.map((k) => [k, centerRows.find((c) => c.code === CENTERS[k].code).id]));

// ------------------------------------------------------------ المعلمون
const teachers = new Map(); // المفتاح: رقم الهوية (أو الاسم)
for (const r of rows) {
  const k = r.nid || norm(r.teacher);
  if (!teachers.has(k)) teachers.set(k, { key: k, rows: [] });
  teachers.get(k).rows.push(r);
}
const usedPhones = new Set();
const creds = [];
let n = 0;
for (const t of teachers.values()) {
  n += 1;
  const first = t.rows[0];
  const username = `tch${String(n).padStart(2, '0')}`;
  const password = randomBytes(9).toString('base64url');
  const created = await s.auth.admin.createUser({ email: `${username}@users.${domain}`, password, email_confirm: true });
  if (created.error) throw new Error(`${username}: ${created.error.message}`);
  t.id = created.data.user.id;
  const cc = CENTERS[first.ck].country_code;
  let phone = phoneOf(first.phone, cc);
  if (phone && usedPhones.has(phone)) phone = null;
  if (phone) usedPhones.add(phone);
  const gender = (t.rows.map((r) => r.gender).find((g) => g !== 'mixed') ?? 'f') === 'm' ? 'm' : 'f';
  must(
    await s.from('profiles').insert({
      id: t.id, full_name: first.teacher, username, account_kind: 'staff', phone, gender,
      // رقم الهوية مشفراً (D29/D82): يلزم PII_ENCRYPTION_KEY؛ ولا يُكتب نصاً أبداً
      ...nidColumns(first.nid), must_change_password: true,
    }),
    `profile ${username}`,
  );
  const money = CENTERS[first.ck].money;
  const rewardRaw = t.rows.map((r) => r.reward).find((x) => x) ?? '';
  const reward = /^\d+$/.test(rewardRaw) ? `${rewardRaw} ${money}` : rewardRaw;
  must(
    await s.from('staff_details').insert({
      user_id: t.id, marital_status: first.marital || null, residence: first.residence || null,
      qualification: first.qualification || null, ijaza: first.ijaza || null, memorized: first.memorized || null,
      is_muthbit: first.muthbit === 'نعم' ? true : first.muthbit === 'لا' ? false : null, monthly_reward: reward || null,
    }),
    `details ${username}`,
  );
  const cks = [...new Set(t.rows.map((r) => r.ck))];
  must(await s.from('center_memberships').insert(cks.map((k) => ({ user_id: t.id, center_id: centerId[k], role: 'teacher' }))), `membership ${username}`);
  t.username = username;
  t.password = password;
}

// ------------------------------------------------------------ الحلقات والدورات
const taken = new Set();
let circles = 0;
for (const t of teachers.values()) {
  for (const r of t.rows) {
    let name = r.circle;
    const firstName = t.rows[0].teacher.split(' ')[0];
    if (taken.has(`${r.ck}|${name}`)) name = `${name} - ${firstName}`;
    for (let i = 2; taken.has(`${r.ck}|${name}`); i += 1) name = `${r.circle} - ${firstName} ${i}`;
    taken.add(`${r.ck}|${name}`);
    const type = has(r.curriculum, 'تحفيظ') || has(r.curriculum, 'تثبيت') ? 'hifz' : 'course';
    const mode = has(r.modeRaw, 'الكترون') ? (has(r.modeRaw, 'وجاهي') ? 'hybrid' : 'online') : 'in_person';
    const note = [r.days, r.time].filter(Boolean).join(' — ').slice(0, 300);
    const c = must(
      await s.from('circles').insert({
        center_id: centerId[r.ck], name: name.slice(0, 120), type, gender: r.gender, capacity: capacityOf(r.count),
        delivery_mode: mode, location: r.place.slice(0, 300) || null, age_group: r.age.slice(0, 200) || null,
        curriculum: r.curriculum.slice(0, 300) || null, schedule_note: note || null, supervisor_name: r.supervisor.slice(0, 200) || null,
      }).select('id').single(),
      `circle ${name}`,
    );
    must(await s.from('circle_teachers').insert({ circle_id: c.id, user_id: t.id, kind: 'main', valid_from: day(-60) }), 'circle_teachers');
    must(await s.from('circle_schedule_slots').insert(weekdays(r.days).map((weekday) => ({ circle_id: c.id, weekday, valid_from: day(-60) }))), 'schedule');
    if (type === 'course') must(await s.from('courses').insert({ circle_id: c.id, title: name.slice(0, 120), subject: (r.curriculum || null)?.slice(0, 120) ?? null, pass_mark: 60 }), 'course');
    creds.push({ teacher: t.rows[0].teacher, username: t.username, password: t.password, center: CENTERS[r.ck].name, circle: name });
    circles += 1;
  }
}

const q = (v) => `"${String(v).replace(/"/g, '""')}"`;
writeFileSync(outCsv, '﻿' + ['المعلم,اسم الدخول,كلمة المرور المؤقتة,المركز,الحلقة', ...creds.map((c) => [c.teacher, c.username, c.password, c.center, c.circle].map(q).join(','))].join('\n'), 'utf8');
console.log(`تم: ${usedKeys.length} مراكز، ${circles} حلقة/دورة، ${teachers.size} معلماً. بيانات الدخول في ${outCsv}`);
