-- D225 ن-1 (spec/92): تسجيل طالب غير مسجل من تقرير المعلم باسم مستخدم مؤقت، وإكمال هويته لاحقاً
begin;
select plan(30);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
-- حمولة إنشاء من التقرير
create function pg_temp.pl(p_name text, p_user text, p_circle text, p_start text default null) returns jsonb language sql as $$
  select jsonb_build_object('kind', 'student', 'full_name', p_name, 'username', p_user, 'pending_identity', true,
                            'circle_id', p_circle, 'start_date', coalesce(p_start, to_char(date_trunc('month', current_date), 'YYYY-MM-DD')),
                            'program', 'hifz')
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b8000000-0000-0000-0000-000000000001', 'مركز الطالب الجديد', 'TNS', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('b8000000-0000-0000-0000-000000000002', 'معلم الحلقة', 'test.tns.teacher', 'staff'),
  ('b8000000-0000-0000-0000-000000000003', 'معلم آخر', 'test.tns.other', 'staff'),
  ('b8000000-0000-0000-0000-000000000004', 'طالب قائم', 'test.tns.a', 'student'),
  ('b8000000-0000-0000-0000-000000000005', 'مدير التجربة', 'test.tns.admin', 'staff');
insert into public.user_global_roles (user_id, role) values ('b8000000-0000-0000-0000-000000000005', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('b8000000-0000-0000-0000-000000000014', 'b8000000-0000-0000-0000-000000000004', 'b8000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, programs) values
  ('b8000000-0000-0000-0000-000000000021', 'b8000000-0000-0000-0000-000000000001', 'حلقة الجديد', 'hifz', '{hifz,tathbeet}'),
  ('b8000000-0000-0000-0000-000000000022', 'b8000000-0000-0000-0000-000000000001', 'حلقة أخرى', 'hifz', '{hifz}');
insert into public.center_memberships (user_id, center_id, role) values
  ('b8000000-0000-0000-0000-000000000002', 'b8000000-0000-0000-0000-000000000001', 'teacher'),
  ('b8000000-0000-0000-0000-000000000003', 'b8000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('b8000000-0000-0000-0000-000000000021', 'b8000000-0000-0000-0000-000000000002', 'main', '2026-09-01'),
  ('b8000000-0000-0000-0000-000000000022', 'b8000000-0000-0000-0000-000000000003', 'main', '2026-09-01');

-- ---------------------------------------------------------------- الصلاحية والاسم المؤقت
select ok(exists (select 1 from public.role_permissions where role = 'teacher' and permission = 'students.create_from_sheet' and scope = 'circle'),
  'students.create_from_sheet للمعلم في حلقته');
select ok(not exists (select 1 from public.role_permissions where role in ('student', 'guardian', 'accountant') and permission = 'students.create_from_sheet'),
  'ولا تُمنح للطالب وولي الأمر والمحاسب');

select pg_temp.login('b8000000-0000-0000-0000-000000000002');
set local role authenticated;
create temp table tmp_name as select public.next_temp_student_username() as u;
select matches((select u from tmp_name), '^tmp[.][0-9]{4,}$', 'اسم مستخدم مؤقت tmp.NNNN');
select isnt(public.next_temp_student_username(), (select u from tmp_name), 'ولا يتكرر');

-- ---------------------------------------------------------------- التفويض
select is(public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  pg_temp.pl('محمود هيثم جرادة', 'tmp.9001', 'b8000000-0000-0000-0000-000000000021'),
  '20000000-0000-0000-0000-000000000001') ->> 'status', 'authorized', 'المعلم يسجل طالباً من التقرير في حلقته');
select throws_ok($$select public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  pg_temp.pl('طالب في حلقة غيره', 'tmp.9002', 'b8000000-0000-0000-0000-000000000022'), '20000000-0000-0000-0000-000000000002')$$,
  'P0001', 'forbidden', 'ولا يسجل في حلقة غيره');
select throws_ok($$select public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  pg_temp.pl('طالب باسم عادي', 'normal.name', 'b8000000-0000-0000-0000-000000000021'), '20000000-0000-0000-0000-000000000003')$$,
  'P0001', 'validation_failed', 'اسم المستخدم للطالب الجديد مؤقت فقط');
select throws_ok($$select public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  pg_temp.pl('طالب قائم', 'tmp.9003', 'b8000000-0000-0000-0000-000000000021'), '20000000-0000-0000-0000-000000000004')$$,
  'P0001', 'validation_failed', 'الاسم الموجود في المركز لا يُسجَّل ثانية (D118)');
select throws_ok($$select public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  pg_temp.pl('طالب بتاريخ لاحق', 'tmp.9004', 'b8000000-0000-0000-0000-000000000021', to_char(current_date + 40, 'YYYY-MM-DD')), '20000000-0000-0000-0000-000000000005')$$,
  'P0001', 'validation_failed', 'بداية التسجيل لا تكون في المستقبل');
select throws_ok($$select public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  pg_temp.pl('طالب بحلقة مركز آخر', 'tmp.9005', 'b8000000-0000-0000-0000-000000000021') || '{"global_roles": ["admin"]}'::jsonb,
  '20000000-0000-0000-0000-000000000006')$$, 'P0001', 'validation_failed', 'ولا أدوار ولا عضويات مع الطالب الجديد');
-- سحب الصلاحية من دور المعلم («الصلاحيات»، D160): لا يسجل ولو كان يضيف طلاباً بـ D147
reset role;
insert into public.role_permission_overrides (role, permission, mode, updated_by)
  values ('teacher', 'students.create_from_sheet', 'revoke', 'b8000000-0000-0000-0000-000000000005');
select pg_temp.login('b8000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  pg_temp.pl('طالب بعد السحب', 'tmp.9006', 'b8000000-0000-0000-0000-000000000021'), '20000000-0000-0000-0000-000000000007')$$,
  'P0001', 'forbidden', 'سحب الصلاحية يمنع التسجيل من التقرير');
reset role;
delete from public.role_permission_overrides where role = 'teacher' and permission = 'students.create_from_sheet';

-- «tmp.» محجوزة في الإنشاء العادي وتغيير اسم المستخدم
select pg_temp.login('b8000000-0000-0000-0000-000000000005');
set local role authenticated;
select throws_ok($$select public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  jsonb_build_object('kind', 'student', 'full_name', 'طالب بالاسم المحجوز', 'username', 'tmp.0500'), '20000000-0000-0000-0000-000000000008')$$,
  'P0001', 'validation_failed', '«tmp.» محجوزة في الإنشاء العادي');
select throws_ok($$select public.authorize_admin_action('users.change_username', null,
  jsonb_build_object('user_id', 'b8000000-0000-0000-0000-000000000004', 'username', 'tmp.0501'), '20000000-0000-0000-0000-000000000009')$$,
  'P0001', 'validation_failed', 'وفي تغيير اسم المستخدم');
select is(public.authorize_admin_action('users.create', 'b8000000-0000-0000-0000-000000000001',
  jsonb_build_object('kind', 'student', 'full_name', 'طالب عادي جديد', 'username', 'test.tns.new'), '20000000-0000-0000-0000-00000000000a') ->> 'status',
  'authorized', 'والإنشاء العادي باقٍ كما كان');

-- ن-2: سياق الرفع يحمل صلاحية التسجيل ومركز الحلقة
reset role;
select pg_temp.login('b8000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.teacher_sheet_context('b8000000-0000-0000-0000-000000000021', date_trunc('month', current_date)::date) ->> 'can_create_student')::boolean, true,
  'السياق: معلم الحلقة يسجل طلاباً جدداً');
select is(public.teacher_sheet_context('b8000000-0000-0000-0000-000000000021', date_trunc('month', current_date)::date) ->> 'center_id', 'b8000000-0000-0000-0000-000000000001',
  'ومركز الحلقة');

-- ---------------------------------------------------------------- التنفيذ
reset role;
select private.claim_admin_intent((select id from private.admin_intents where idempotency_key = '20000000-0000-0000-0000-000000000001'),
  'b8000000-0000-0000-0000-000000000002', pg_temp.pl('محمود هيثم جرادة', 'tmp.9001', 'b8000000-0000-0000-0000-000000000021'));
create temp table made as select private.apply_user_create(
  (select id from private.admin_intents where idempotency_key = '20000000-0000-0000-0000-000000000001'),
  'b8000000-0000-0000-0000-000000000031') as j;
select is((select username::text from public.profiles where id = 'b8000000-0000-0000-0000-000000000031'), 'tmp.9001', 'الحساب باسم المستخدم المؤقت');
select is((select pending_identity from public.students where profile_id = 'b8000000-0000-0000-0000-000000000031'), true, 'وعلامة «بيانات ناقصة»');
select is((select home_center_id from public.students where profile_id = 'b8000000-0000-0000-0000-000000000031'), 'b8000000-0000-0000-0000-000000000001'::uuid, 'في مركز الحلقة');
select is((select e.start_date from public.enrollments e where e.student_id = (select (j ->> 'student_id')::uuid from made) and e.status = 'active'),
  date_trunc('month', current_date)::date, 'ومسجل في الحلقة من أول الشهر');
select is((select e.program from public.enrollments e where e.student_id = (select (j ->> 'student_id')::uuid from made)), 'hifz', 'ببرنامج الصف');
select is((select pending_identity from public.students where id = 'b8000000-0000-0000-0000-000000000014'), false, 'والطلاب القائمون بلا علامة');

-- ن-3: الحساب المؤقت لا يُفعَّل ولا تُعاد كلمته ولا يُغيَّر اسمه إلا بإكمال الهوية (ولو للمدير)
select pg_temp.login('b8000000-0000-0000-0000-000000000005');
set local role authenticated;
select throws_ok($$select public.authorize_admin_action('users.enable', null,
  jsonb_build_object('user_id', 'b8000000-0000-0000-0000-000000000031', 'reason', 'تفعيل مباشر'), '20000000-0000-0000-0000-000000000011')$$,
  'P0001', 'validation_failed', 'لا تفعيل للحساب المؤقت قبل الهوية');
select throws_ok($$select public.authorize_admin_action('users.reset_password', null,
  jsonb_build_object('user_id', 'b8000000-0000-0000-0000-000000000031'), '20000000-0000-0000-0000-000000000012')$$,
  'P0001', 'validation_failed', 'ولا إعادة كلمته');
select throws_ok($$select public.authorize_admin_action('users.change_username', null,
  jsonb_build_object('user_id', 'b8000000-0000-0000-0000-000000000031', 'username', 'some.name'), '20000000-0000-0000-0000-000000000013')$$,
  'P0001', 'validation_failed', 'ولا تغيير اسمه');
reset role;

-- ---------------------------------------------------------------- إكمال الهوية
select throws_ok($$select private.complete_student_identity('b8000000-0000-0000-0000-000000000002', 'b8000000-0000-0000-0000-000000000031', '400123456')$$,
  'P0001', 'invalid_state', 'لا إكمال قبل حفظ الهوية');
update public.profiles set national_id_hash = repeat('c', 64), national_id_last4 = '3456', national_id_enc = convert_to('v1:x', 'UTF8')
 where id = 'b8000000-0000-0000-0000-000000000031';
select throws_ok($$select private.complete_student_identity('b8000000-0000-0000-0000-000000000003', 'b8000000-0000-0000-0000-000000000031', '400123456')$$,
  'P0001', 'forbidden', 'معلم حلقة أخرى لا يكمل الهوية');
select is(private.complete_student_identity('b8000000-0000-0000-0000-000000000002', 'b8000000-0000-0000-0000-000000000031', '400123456') ->> 'username',
  '400123456', 'معلم الحلقة يكمل: اسم المستخدم = رقم الهوية (D170)');
select is((select pending_identity from public.students where profile_id = 'b8000000-0000-0000-0000-000000000031'), false, 'وتزول العلامة');
select throws_ok($$select private.complete_student_identity('b8000000-0000-0000-0000-000000000002', 'b8000000-0000-0000-0000-000000000031', '400123456')$$,
  'P0001', 'invalid_state', 'ولا يُكمل مرتين');

select * from finish();
rollback;
