-- المرحلة 2: الهيكل الإداري. عزل المراكز، ونطاقات O/S/K، وقواعد التسجيل، وRPC، وعمليات Admin على الطلاب (AC-2.x)
begin;
select plan(73);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;

-- مراكز: A (إعداد D4 مغلق افتراضياً) و B
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'Africa/Cairo'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'SA', 'SAR', 'Asia/Riyadh');

-- الأشخاص
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم 2', 'teacher.two', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000013', 'طالب ب', 'student.bee', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي 1', null, 'guardian', null, '+2010001'),
  ('a0000000-0000-0000-0000-000000000022', 'ولي ب', null, 'guardian', null, '+2010002'),
  ('a0000000-0000-0000-0000-000000000031', 'سكرتير', 'secretary.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000041', 'طالبة', 'student.girl', 'student', 'f', null);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000031', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b'),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000041', 'c0000000-0000-0000-0000-00000000000a');
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true),
  ('a0000000-0000-0000-0000-000000000022', '51000000-0000-0000-0000-000000000003', true);
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة أ2', 'course', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-00000000000a', 'حلقة بنات', 'hifz', 'f');
insert into public.circle_teachers (circle_id, user_id, kind) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main');
insert into public.enrollments (student_id, circle_id) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c');

-- ======================= الرؤية والعزل =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((select count(*) from public.students where status = 'active'
  and home_center_id in ('c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b')),
  4::bigint, 'القراءة العامة تشمل الطلاب النشطين في المركزين');
select is((select count(*) from public.enrollments where status = 'active'
  and center_id in ('c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b')),
  2::bigint, 'القراءة العامة تشمل تسجيلات المركزين');
select set_config('request.headers', '{"x-sufraa-role":"teacher"}', true);
select is((select count(*) from public.students), 0::bigint, 'جلسة المعلم لمدير بلا حلقات لا تكشف الطلاب');
select is((select count(*) from public.enrollments), 0::bigint, 'جلسة المعلم لمدير بلا حلقات لا تكشف التسجيلات');
select set_config('request.headers', '{}', true);

reset role;
insert into public.user_permission_denials (user_id, permission, created_by) values
  ('a0000000-0000-0000-0000-000000000001', 'students.read', 'a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((select count(*) from public.students), 0::bigint, 'السحب الفردي يحجب القراءة العامة للطلاب');
select is((select count(*) from public.enrollments), 0::bigint, 'السحب الفردي يحجب القراءة العامة للتسجيلات');
reset role;
delete from public.user_permission_denials where user_id = 'a0000000-0000-0000-0000-000000000001' and permission = 'students.read';

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select results_eq($$select name from public.circles order by name$$, $$values ('حلقة أ1')$$, 'المعلم يرى حلقته فقط (O)');
select results_eq($$select id::text from public.students$$, $$values ('51000000-0000-0000-0000-000000000001')$$, 'المعلم يرى طلاب حلقته فقط');
select results_eq($$select count(*)::int from public.enrollments$$, $$values (1)$$, 'ويرى تسجيلات طلابه فقط');
select results_eq($$select username::text from public.profiles order by username$$,
  $$values ('student.one'), ('teacher.one'), (null)$$, 'المعلم يرى ملفه وطالب حلقته وولي أمره (لا الآخرين)');
select results_eq($$select count(*)::int from public.circle_teachers$$, $$values (1)$$, 'يرى تكليف حلقته');
select is((select count(*)::int from public.guardian_students), 1, 'ويرى ولي أمر طالبه');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is((select count(*)::int from public.circles), 0, 'معلم بلا تكليف: لا حلقات');
select is((select count(*)::int from public.students), 0, 'ولا طلاب');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select results_eq($$select id::text from public.students$$, $$values ('51000000-0000-0000-0000-000000000001')$$, 'الطالب يرى نفسه فقط (S)');
select results_eq($$select name from public.circles$$, $$values ('حلقة أ1')$$, 'ويرى حلقته فقط');
select results_eq($$select count(*)::int from public.enrollments$$, $$values (1)$$, 'ولا يرى تسجيلات زملائه');
select is((select count(*)::int from public.centers), 1, 'ويرى مركزه');
select ok((select count(*) from public.profiles where username = 'teacher.one') = 1, 'ويرى معلمه');
select ok((select count(*) from public.profiles where username = 'student.two') = 0, 'ولا يرى زميلاً');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select results_eq($$select id::text from public.students$$, $$values ('51000000-0000-0000-0000-000000000001')$$, 'ولي الأمر يرى ابنه فقط (K)');
select results_eq($$select name from public.circles$$, $$values ('حلقة أ1')$$, 'وحلقة ابنه');
select ok((select count(*) from public.profiles where username = 'student.one') = 1, 'وملف ابنه');
select ok((select count(*) from public.profiles where full_name = 'ولي ب') = 0, 'ولا ملف ولي أمر آخر');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select results_eq($$select name from public.circles$$, $$values ('حلقة ب1')$$, 'مشرف مركز ب يرى مركزه فقط');
select results_eq($$select count(*)::int from public.students$$, $$values (1)$$, 'وطلاب مركزه فقط');

-- كتابة مباشرة محظورة
select throws_ok($$insert into public.circles (center_id, name, type) values ('c0000000-0000-0000-0000-00000000000b', 'x1', 'hifz')$$,
  '42501', null, 'لا كتابة مباشرة على circles');
select throws_ok($$update public.students set status = 'left'$$, '42501', null, 'ولا على students');
select throws_ok($$delete from public.enrollments$$, '42501', null, 'ولا على enrollments');

-- ======================= RPC: المراكز =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select matches(pg_temp.err($$select public.upsert_center(p_name => 'مركز ج', p_code => 'CC', p_country => 'EG', p_currency => 'EGP', p_timezone => 'Africa/Cairo')$$),
  'forbidden', 'مشرف المركز لا ينشئ مراكز');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
set local role authenticated;
select is(public.upsert_center(p_name => 'مركز هـ', p_code => 'CE', p_country => 'EG', p_currency => 'EGP', p_timezone => 'Africa/Cairo') ->> 'code',
  'CE', 'D77: المدير بلا MFA ينشئ مركزاً (المصادقة الثنائية اختيارية)');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
create temp table r_center as select public.upsert_center(p_name => 'مركز ج', p_code => 'cc2', p_country => 'eg', p_currency => 'egp', p_timezone => 'Africa/Cairo') as j;
select is((select j ->> 'code' from r_center), 'CC2', 'المدير بـ aal2 ينشئ مركزاً، والرمز يُحوَّل لحروف كبيرة');
select matches(pg_temp.err($$select public.upsert_center(p_name => 'مركز ج', p_code => 'CC3', p_country => 'EG', p_currency => 'EGP')$$),
  'conflict', 'اسم مكرر: conflict');
select matches(pg_temp.err($$select public.upsert_center(p_name => 'مركز د', p_code => 'CD', p_country => 'EG', p_currency => 'EGP', p_timezone => 'Not/AZone')$$),
  'validation_failed', 'منطقة زمنية غير صالحة');
select matches(pg_temp.err(format($$select public.upsert_center(p_id => %L, p_name => 'اسم جديد', p_expected_version => 99)$$, (select j ->> 'id' from r_center))),
  'stale_version', 'إصدار قديم: stale_version');
select matches(pg_temp.err(format($$select public.upsert_center(p_id => %L, p_settings => '{"allow_supervisor_manage": "yes"}'::jsonb, p_expected_version => 1)$$, (select j ->> 'id' from r_center))),
  'validation_failed', 'قيمة إعداد من نوع خاطئ');
select matches(pg_temp.err(format($$select public.upsert_center(p_id => %L, p_settings => '{"is_admin": true}'::jsonb, p_expected_version => 1)$$, (select j ->> 'id' from r_center))),
  'validation_failed', 'مفتاح إعداد غير معروف مرفوض');
select is((public.upsert_center(p_id => (select (j ->> 'id')::uuid from r_center), p_settings => '{"allow_supervisor_manage": true}'::jsonb, p_expected_version => 1) -> 'settings' ->> 'allow_supervisor_manage'),
  'true', 'تعديل الإعدادات بإصدار صحيح');

-- ======================= RPC: الحلقات (D101: لا مفتاح D4) =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select ok(true, 'D101: بلا مفتاح D4 (انظر 34_center_supervisor للصلاحيات)');

-- D65: مشرف المركز يفتح الحلقة من برنامج مسموح لمركزه (الإنشاء الحر للأدوار العامة فقط)
reset role;
insert into public.programs (id, name, type) values ('e0000000-0000-0000-0000-000000000001', 'برنامج تحفيظ', 'hifz');
insert into public.center_programs (center_id, program_id) values
  ('c0000000-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-000000000001');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
create temp table r_circle as select public.create_circle_from_program('c0000000-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-000000000001', 'حلقة جديدة', 1) as j;
select is((select j ->> 'name' from r_circle), 'حلقة جديدة', 'مشرف المركز ينشئ حلقة في مركزه من برنامج مسموح (D65)');
select matches(pg_temp.err($$select public.create_circle_from_program('c0000000-0000-0000-0000-00000000000b', 'e0000000-0000-0000-0000-000000000001', 'حلقة غريبة', null)$$),
  'forbidden|not_found', 'ولا ينشئ في مركز آخر');
select matches(pg_temp.err(format($$select public.upsert_circle(p_id => %L, p_type => 'course', p_expected_version => 1)$$, (select j ->> 'id' from r_circle))),
  'invalid_state', 'نوع الحلقة لا يتغير');

-- ======================= RPC: المعلمون والدورات =======================
select matches(pg_temp.err(format($$select public.assign_circle_teacher(%L, 'a0000000-0000-0000-0000-000000000005', 'main')$$, (select j ->> 'id' from r_circle))),
  'invalid_state', 'معلم من مركز آخر مرفوض');
select is((public.assign_circle_teacher((select (j ->> 'id')::uuid from r_circle), 'a0000000-0000-0000-0000-000000000003', 'main') ->> 'kind'), 'main', 'تعيين معلم رئيسي');
select is((public.assign_circle_teacher((select (j ->> 'id')::uuid from r_circle), 'a0000000-0000-0000-0000-000000000004', 'main') ->> 'kind'), 'main', 'رئيسي جديد يحل محل القديم');
select is((select count(*)::int from public.circle_teachers where circle_id = (select (j ->> 'id')::uuid from r_circle) and kind = 'main' and valid_to is null),
  1, 'معلم رئيسي نشط واحد فقط');
select matches(pg_temp.err($$select public.upsert_course('c1000000-0000-0000-0000-00000000000a', 'دورة على حلقة تحفيظ')$$),
  'invalid_state', 'الدورة تتطلب حلقة من نوع دورة');
select is((public.upsert_course('c1000000-0000-0000-0000-00000000000b', 'أحكام التجويد', 'تجويد', null, null, null, 70) ->> 'pass_mark'), '70.00', 'إنشاء دورة بدرجة نجاح');

-- ======================= RPC: التسجيل =======================
select matches(pg_temp.err(format($$select public.enroll_student('51000000-0000-0000-0000-000000000002', %L)$$, (select j ->> 'id' from r_circle))),
  'no_error', 'تسجيل طالب في حلقة بمركزه');
select matches(pg_temp.err(format($$select public.enroll_student('51000000-0000-0000-0000-000000000001', %L)$$, (select j ->> 'id' from r_circle))),
  'invalid_state', 'الحلقة ممتلئة (سعة 1)');
select matches(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a')$$),
  'no_error', 'تسجيل في حلقة التحفيظ');
select matches(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a')$$),
  'conflict', 'تسجيل مكرر مرفوض');
select matches(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a')$$),
  'forbidden', 'تسجيل طالب من مركز آخر: forbidden (cross_center)');
select matches(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000d')$$),
  'invalid_state', 'طالب في حلقة بنات: gender_mismatch');
create temp table r_enr as select public.enroll_student('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', null, '77000000-0000-0000-0000-000000000001') as j;
select is((public.enroll_student('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', null, '77000000-0000-0000-0000-000000000001') ->> 'id'),
  (select j ->> 'id' from r_enr), 'إعادة الإرسال بنفس client_op_id ترجع السجل نفسه');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and circle_id = 'c1000000-0000-0000-0000-00000000000b'),
  1, 'دون تكرار');

-- المعلم لا يكرّر تسجيل طالب مسجَّل في حلقته (والتسجيل من حلقة أخرى بالمركز في 170، D300)
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select matches(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a')$$),
  'conflict', 'المعلم لا يكرّر تسجيل طالب حلقته');

-- ======================= المدير: تسجيل عبر المراكز (المصفوفة المعتمدة) =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select matches(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a')$$),
  'no_error', 'المدير (cross_center) يسجّل طالباً من مركز آخر');

-- ======================= الطلاب وأولياء الأمور =======================
select matches(pg_temp.err($$select public.link_guardian('a0000000-0000-0000-0000-000000000011', '51000000-0000-0000-0000-000000000001')$$),
  'invalid_state', 'الطالب ليس ولي أمر نفسه');
select is((public.link_guardian('a0000000-0000-0000-0000-000000000022', '51000000-0000-0000-0000-000000000001', 'mother', true) ->> 'is_primary'), 'true', 'ربط ولي أمر كأساسي');
select is((select count(*)::int from public.guardian_students where student_id = '51000000-0000-0000-0000-000000000001' and is_primary), 1, 'ولي أمر أساسي واحد فقط');

select is((public.update_student('51000000-0000-0000-0000-000000000002', p_status => 'left', p_expected_version => 1) ->> 'status'), 'left', 'مغادرة طالب');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000002' and status = 'active'), 0, 'المغادرة تنهي تسجيلاته النشطة');
select isnt((select left_at from public.students where id = '51000000-0000-0000-0000-000000000002'), null, 'ويُسجَّل تاريخ المغادرة');
select matches(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000b')$$),
  'invalid_state', 'طالب غادر لا يُسجَّل');

-- ======================= عمليات Admin على الطلاب: نطاقات O و K و المركز =======================
reset role;
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000003', 'aal1', 'users.reset_password', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000011')), null, 'معلم الحلقة يعيد تعيين كلمة طالبه (O)');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000004', 'aal1', 'users.reset_password', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000011')), 'forbidden:students.reset_password', 'معلم آخر بلا تكليف: مرفوض');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000021', 'aal1', 'users.reset_password', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000011')), null, 'ولي الأمر يعيد تعيين كلمة ابنه (K)');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000021', 'aal1', 'users.reset_password', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000013')), 'forbidden:students.reset_password', 'ولا كلمة طالب غير ابنه');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000005', 'aal1', 'users.reset_password', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000011')), 'forbidden:students.reset_password', 'مشرف مركز ب: لا يمس طالب مركز أ');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000002', 'aal1', 'users.reset_password', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000011')), null, 'مشرف مركز الطالب يعيد تعيين كلمته');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000011', 'aal1', 'users.reset_password', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000011')), 'forbidden:self', 'ولا يعيد الطالب كلمة نفسه عبر هذا المسار');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000002', 'aal1', 'users.create', 'c0000000-0000-0000-0000-00000000000a',
  jsonb_build_object('kind', 'guardian', 'full_name', 'ولي', 'phone', '+201099', 'guardian_of', jsonb_build_array('51000000-0000-0000-0000-000000000003'))),
  'forbidden:guardians.link', 'إنشاء ولي أمر وربطه بطالب من مركز آخر مرفوض');

select * from finish();
rollback;
