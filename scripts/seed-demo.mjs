// بيانات عرض واقعية للتطوير المحلي فقط (مركزان، طاقم، طلاب، حلقات بجداول، أعمال وحضور واختبار معتمد).
//   node --env-file=apps/web/.env.local scripts/seed-demo.mjs
// كلمة مرور كل حسابات العرض: Demo-Local-2026!x  (لا تُستخدم في أي بيئة غير محلية). يرفض العمل إن لم يكن العنوان محلياً.
import { createRequire } from 'node:module';

const require = createRequire(new URL('../apps/web/package.json', import.meta.url));
const { createClient } = require('@supabase/supabase-js');

const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
const domain = process.env.NEXT_PUBLIC_ACADEMY_DOMAIN ?? 'academy.local';
if (!url || !key) throw new Error('يلزم NEXT_PUBLIC_SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY');
if (!/^https?:\/\/(127\.0\.0\.1|localhost|\[::1\])/.test(url)) throw new Error('هذا السكربت للتطوير المحلي فقط');

const PASSWORD = 'Demo-Local-2026!x';
const s = createClient(url, key, { auth: { persistSession: false } });
const must = (r, what) => {
  if (r.error) throw new Error(`${what}: ${r.error.message}`);
  return r.data;
};

const day = (offset = 0) => new Date(Date.now() + offset * 86_400_000).toISOString().slice(0, 10);

async function user(username, fullName, kind, extra = {}) {
  const email = kind === 'guardian' ? `tel.${extra.phone.replace(/\D/g, '')}@users.${domain}` : `${username}@users.${domain}`;
  const created = await s.auth.admin.createUser({ email, password: PASSWORD, email_confirm: true });
  if (created.error) throw new Error(`${username}: ${created.error.message}`);
  const id = created.data.user.id;
  must(
    await s.from('profiles').insert({
      id,
      full_name: fullName,
      username: kind === 'guardian' ? null : username,
      account_kind: kind,
      phone: extra.phone ?? null,
      gender: extra.gender ?? null,
      must_change_password: false,
    }),
    `profile ${username}`,
  );
  return id;
}

// ---------------- المراكز
const centers = must(
  await s
    .from('centers')
    .insert([
      { name: 'مركز الرمال', code: 'NOOR', country_code: 'PS', currency: 'ILS', timezone: 'Asia/Gaza', settings: {} },
      { name: 'مركز دير البلح', code: 'FURQAN', country_code: 'PS', currency: 'ILS', timezone: 'Asia/Gaza', settings: {} },
    ])
    .select('id, code'),
  'centers',
);
const noor = centers.find((c) => c.code === 'NOOR').id;
const furqan = centers.find((c) => c.code === 'FURQAN').id;

// ---------------- الطاقم
const supNoor = await user('sup.noor', 'الشيخ محمود أبو شمالة', 'staff');
const supFurqan = await user('sup.furqan', 'الشيخ إبراهيم النجار', 'staff');
const tAbdullah = await user('t.abdullah', 'المعلم عبد الله الغول', 'staff');
const tYusuf = await user('t.yusuf', 'المعلم يوسف البطش', 'staff');
const tOmar = await user('t.omar', 'المعلم عمر العكلوك', 'staff');
const member = (user_id, center_id, role) => ({ user_id, center_id, role });
must(
  await s.from('center_memberships').insert([
    member(supNoor, noor, 'center_supervisor'),
    member(supFurqan, furqan, 'center_supervisor'),
    member(tAbdullah, noor, 'teacher'),
    member(tYusuf, noor, 'teacher'),
    member(tOmar, furqan, 'teacher'),
  ]),
  'memberships',
);

// ---------------- الحلقات والجداول
const circles = must(
  await s
    .from('circles')
    .insert([
      { center_id: noor, name: 'حلقة الفاتحة', type: 'hifz', gender: 'mixed', capacity: 15 },
      { center_id: noor, name: 'حلقة البقرة', type: 'hifz', gender: 'mixed', capacity: 15 },
      { center_id: noor, name: 'دورة التجويد', type: 'course', gender: 'mixed', capacity: 25 },
      { center_id: furqan, name: 'حلقة الأقصى', type: 'hifz', gender: 'mixed', capacity: 15 },
    ])
    .select('id, name'),
  'circles',
);
const C = Object.fromEntries(circles.map((c) => [c.name, c.id]));
must(
  await s.from('circle_teachers').insert([
    { circle_id: C['حلقة الفاتحة'], user_id: tAbdullah, kind: 'main', valid_from: day(-60) },
    { circle_id: C['حلقة البقرة'], user_id: tYusuf, kind: 'main', valid_from: day(-60) },
    { circle_id: C['دورة التجويد'], user_id: tYusuf, kind: 'main', valid_from: day(-60) },
    { circle_id: C['حلقة الأقصى'], user_id: tOmar, kind: 'main', valid_from: day(-60) },
  ]),
  'circle_teachers',
);
must(
  await s.from('circle_schedule_slots').insert(
    circles.flatMap((c) => [1, 2, 3, 4, 5, 6, 7].map((weekday) => ({ circle_id: c.id, weekday, valid_from: day(-60) }))),
  ),
  'schedule',
);
must(
  await s.from('courses').insert({ circle_id: C['دورة التجويد'], title: 'دورة أحكام التجويد', subject: 'التجويد', pass_mark: 60 }),
  'course',
);

// ---------------- الطلاب
const names = {
  [C['حلقة الفاتحة']]: ['أحمد الشوا', 'محمد الفرا', 'يوسف أبو جزر', 'عمر حمدان', 'علي قشطة'],
  [C['حلقة البقرة']]: ['زياد السقا', 'حمزة المصري', 'بلال الهندي'],
  [C['دورة التجويد']]: ['إلياس أبو سيف', 'مصعب مطر'],
  [C['حلقة الأقصى']]: ['سلمان الأغا', 'أنس عاشور', 'عبد الرحمن زقوت', 'خالد اللولو'],
};
const studentIds = [];
let n = 0;
for (const [circle, list] of Object.entries(names)) {
  const center = circle === C['حلقة الأقصى'] ? furqan : noor;
  for (const full of list) {
    n += 1;
    const uname = `stu${String(n).padStart(2, '0')}`;
    const pid = await user(uname, full, 'student', { gender: 'm' });
    const st = must(await s.from('students').insert({ profile_id: pid, home_center_id: center, joined_at: day(-50) }).select('id').single(), 'student');
    must(await s.from('enrollments').insert({ student_id: st.id, circle_id: circle, start_date: day(-45) }), 'enrollment');
    studentIds.push({ id: st.id, circle, center, teacher: circle === C['حلقة الأقصى'] ? tOmar : circle === C['حلقة الفاتحة'] ? tAbdullah : tYusuf, name: full });
  }
}
// ولي أمر لأول طالبين
const guardian = await user('g1', 'والد أحمد الشوا', 'guardian', { phone: '+970599123401' });
must(await s.from('guardian_students').insert({ guardian_id: guardian, student_id: studentIds[0].id, relation: 'father', is_primary: true }), 'guardian');

// ---------------- حضور المعلمين وأعمال الطلاب (آخر 10 أيام)
const teachers = [[tAbdullah, noor], [tYusuf, noor], [tOmar, furqan]];
const attendance = [];
for (let d = -9; d <= -1; d += 1) for (const [uid, cid] of teachers) if (!(d === -3 && uid === tYusuf)) attendance.push({ user_id: uid, center_id: cid, work_date: day(d), status: 'present' });
must(await s.from('teacher_attendance').insert(attendance), 'teacher_attendance');

const work = [];
const stuAtt = [];
studentIds.forEach((st, i) => {
  for (let d = -9; d <= 0; d += 1) {
    if ((i + d) % 4 === 0) continue; // تفاوت واقعي في الانتظام
    const common = { student_id: st.id, circle_id: st.circle, center_id: st.center, teacher_id: st.teacher, entered_by: st.teacher, work_date: day(d) };
    work.push({ ...common, kind: 'new_memorization', quarters: 2 + ((i + d + 20) % 5) });
    if (d % 2 === 0) work.push({ ...common, kind: 'review', quarters: 4 + ((i + d + 20) % 8) });
    stuAtt.push({ student_id: st.id, circle_id: st.circle, center_id: st.center, work_date: day(d), status: (i + d + 20) % 9 === 0 ? 'absent' : (i + d + 20) % 7 === 0 ? 'late' : 'present', entered_by: st.teacher });
  }
});
must(await s.from('student_work').insert(work), 'student_work');
must(await s.from('student_attendance').insert(stuAtt), 'student_attendance');

// ---------------- قالب واختباران (واحد معتمد وآخر قيد الرصد)
const tpl = must(
  await s
    .from('evaluation_templates')
    .insert({
      name: 'اختبار جزء',
      kind: 'juz_test',
      version: 1,
      criteria: {
        items: [
          { key: 'hifz', label: 'الحفظ', weight: 60, max: 60 },
          { key: 'tajweed', label: 'التجويد', weight: 20, max: 20 },
          { key: 'performance', label: 'الأداء', weight: 20, max: 20 },
        ],
        penalties: { mistake: 2, hesitation: 0.5 },
        pass_mark: 60,
      },
      grade_bands: [
        { min: 90, label: 'ممتاز' },
        { min: 80, label: 'جيد جداً' },
        { min: 70, label: 'جيد' },
        { min: 60, label: 'مقبول' },
        { min: 0, label: 'راسب' },
      ],
    })
    .select('*')
    .single(),
  'template',
);
const snapshot = { name: tpl.name, version: 1, kind: tpl.kind, criteria: tpl.criteria, grade_bands: tpl.grade_bands };
const exams = must(
  await s
    .from('exams')
    .insert([
      { title: 'اختبار الجزء الأول: حلقة الفاتحة', kind: 'juz_test', template_id: tpl.id, template_snapshot: snapshot, circle_id: C['حلقة الفاتحة'], center_id: noor, examiner_id: tYusuf, scheduled_at: new Date(Date.now() - 5 * 86_400_000).toISOString(), status: 'scoring' },
      { title: 'اختبار الجزء الثاني: حلقة البقرة', kind: 'juz_test', template_id: tpl.id, template_snapshot: snapshot, circle_id: C['حلقة البقرة'], center_id: noor, examiner_id: tAbdullah, scheduled_at: new Date(Date.now() + 4 * 86_400_000).toISOString(), status: 'scheduled' },
    ])
    .select('id, circle_id'),
  'exams',
);
const first = exams.find((e) => e.circle_id === C['حلقة الفاتحة']);
const roster = studentIds.filter((x) => x.circle === C['حلقة الفاتحة']);
must(await s.from('exam_candidates').insert(roster.map((r) => ({ exam_id: first.id, student_id: r.id }))), 'candidates');
for (const r of exams.filter((e) => e !== first)) {
  const rr = studentIds.filter((x) => x.circle === r.circle_id);
  must(await s.from('exam_candidates').insert(rr.map((x) => ({ exam_id: r.id, student_id: x.id }))), 'candidates2');
}
// نتائج لثلاثة من خمسة (الاختبار الأول قيد الرصد)
const sample = [
  { scores: { hifz: 58, tajweed: 19, performance: 18 }, mistakes: 1, hesitations: 2, total: 92, grade: 'ممتاز' },
  { scores: { hifz: 52, tajweed: 17, performance: 16 }, mistakes: 3, hesitations: 4, total: 77, grade: 'جيد' },
  { scores: { hifz: 40, tajweed: 12, performance: 13 }, mistakes: 6, hesitations: 5, total: 50.5, grade: 'راسب' },
];
must(
  await s.from('exam_results').insert(
    sample.map((x, i) => ({ exam_id: first.id, student_id: roster[i].id, center_id: noor, scores: x.scores, mistakes: x.mistakes, hesitations: x.hesitations, total: x.total, grade: x.grade, passed: x.total >= 60, entered_by: tYusuf })),
  ),
  'results',
);

console.log(`تم: ${centers.length} مركز، ${circles.length} حلقة، ${studentIds.length} طالباً، ${work.length} سجل عمل. كلمة مرور حسابات العرض: ${PASSWORD}`);
console.log('حسابات: sup.noor (مشرف مركز)، t.abdullah و t.yusuf (معلمون)، stu01 (طالب)، والمدير يُنشأ بـ bootstrap-admin.mjs');
