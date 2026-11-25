-- D148 (spec/61): حقول الطالب في شاشة المعلم، ومنع تكرار الهوية، وقياس الخطة بنوع عمل البرنامج.
begin;
select plan(30);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف المركز', 'sup.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب تثبيت', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب قراءة', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب دورة', 'student.three', 'student'),
  ('a0000000-0000-0000-0000-000000000014', 'طالب تحفيظ ودورة', 'student.four', 'student');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circles (id, center_id, name, type, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة المعلم', 'hifz', array['hifz', 'arabic_reading', 'tathbeet']),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000a', 'دورة بلا كتاب', 'course', array['hifz']);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 100, 'tathbeet'),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 100, 'arabic_reading'),
  ('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', current_date - 100, 'hifz');
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c', current_date - 100),
  ('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000c', current_date - 50);
alter table public.student_work disable trigger user;
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, start_idx, end_idx) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', date_trunc('month', current_date)::date, 'tathbeet', 80, null, null),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', date_trunc('month', current_date)::date, 'reading', 12, 1, 3);
alter table public.student_work enable trigger user;
insert into public.student_month_plans (student_id, month, quarters) values
  ('51000000-0000-0000-0000-000000000001', date_trunc('month', current_date)::date, 80),
  ('51000000-0000-0000-0000-000000000002', date_trunc('month', current_date)::date, 12),
  ('51000000-0000-0000-0000-000000000003', date_trunc('month', current_date)::date, 12);

-- ── نوع عمل الخطة ──
select is(private.student_plan_kind('51000000-0000-0000-0000-000000000001'), 'tathbeet', 'التثبيت يُقاس بالتثبيت');
select is(private.student_plan_kind('51000000-0000-0000-0000-000000000002'), 'reading', 'القراءة تُقاس بالقراءة');
select is(private.student_plan_kind('51000000-0000-0000-0000-000000000003'), null, 'دورة بلا كتاب لا تُقاس');
select is(private.student_plan_kind('51000000-0000-0000-0000-000000000004'), 'new_memorization', 'التحفيظ مقدَّم على الدورة');
select is(private.student_plan_done('51000000-0000-0000-0000-000000000001', current_date), 80::numeric, 'منجز التثبيت');

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
create temp table a as select jsonb_array_elements(public.teacher_plan_alerts(null)) j;
select is((select j ->> 'alert' from a where j ->> 'student_id' = '51000000-0000-0000-0000-000000000001'), 'increase', 'من أتم خطة التثبيت: زيادة لا تخفيف');
select is((select j ->> 'alert' from a where j ->> 'student_id' = '51000000-0000-0000-0000-000000000002'), 'increase', 'ومن أتم خطة القراءة كذلك');
select is((select count(*)::int from a where j ->> 'student_id' = '51000000-0000-0000-0000-000000000003'), 0, 'ولا تنبيه لدورة بلا كتاب');
select is((select (x ->> 'done_quarters')::numeric from jsonb_array_elements(public.teacher_plan_progress(null) -> 'students') x
            where x ->> 'student_id' = '51000000-0000-0000-0000-000000000002'), 12::numeric, 'متابعة الخطة تقيس القراءة');

-- ── حقول المعلم ──
select lives_ok($$ select public.teacher_save_student(p_student => '51000000-0000-0000-0000-000000000001', p_full_name => 'طالب تثبيت', p_gender => 'm',
  p_birth_date => '2012-05-06', p_delivery_mode => 'online', p_memorized_juz => 30, p_ahkam => array['advanced'], p_start_date => current_date - 120) $$, 'المعلم يحفظ الحقول الجديدة');
create temp table d as select public.get_student_details('51000000-0000-0000-0000-000000000001') j;
select isnt((select j ->> 'birth_date' from d), null, 'D173 (يعدّل D148): المعلم يقرأ الميلاد بصلاحية التعديل');
select is((select (j ->> 'birth_set')::boolean from d), true, 'ويعرف أنه مسجَّل');
select is((select j ->> 'delivery_mode' from d), 'online', 'نظام التسميع');
select is((select (j ->> 'memorized_juz')::int from d), 30, 'عدد الأجزاء');
select is((select e.start_date from public.enrollments e where e.student_id = '51000000-0000-0000-0000-000000000001'), current_date - 120, 'تاريخ الالتحاق');
select lives_ok($$ select public.teacher_save_student('51000000-0000-0000-0000-000000000001', 'طالب تثبيت', 'm') $$, 'الحفظ بلا الحقول الجديدة');
select is((select public.get_student_details('51000000-0000-0000-0000-000000000001') -> 'ahkam_courses'), '["advanced"]'::jsonb, 'لا يمسحها');
select throws_ok($$ select public.teacher_save_student(p_student => '51000000-0000-0000-0000-000000000001', p_full_name => 'طالب تثبيت', p_gender => 'm', p_start_date => current_date + 1) $$,
  'P0001', 'validation_failed', 'التحاق في المستقبل مرفوض');
select throws_ok($$ select public.teacher_save_student(p_student => '51000000-0000-0000-0000-000000000001', p_full_name => 'طالب تثبيت', p_gender => 'm', p_memorized_juz => 33) $$,
  'P0001', 'validation_failed', 'أكثر من 30 جزءاً مرفوض');
reset role;
select is((select birth_date from public.profiles where id = 'a0000000-0000-0000-0000-000000000011'), '2012-05-06'::date, 'الميلاد باقٍ');

-- ── الهوية ──
set local role authenticated;
select ok(public.authorize_national_id('a0000000-0000-0000-0000-000000000011', 'write'), 'معلم الطالب يكتب هويته');
select lives_ok($$ select public.authorize_national_id('a0000000-0000-0000-0000-000000000011', 'read') $$, 'D173: ويقرؤها كاملة بصلاحية التعديل');
select throws_ok($$ select national_id_hash from public.profiles $$, '42501', null, 'البصمة لا تُقرأ من العميل');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select throws_ok($$ select public.authorize_national_id('a0000000-0000-0000-0000-000000000011', 'write') $$, 'P0001', 'forbidden', 'معلم آخر لا يكتبها');
reset role;
set local role service_role;
select lives_ok($$ select public.admin_store_national_id('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000011', 'v1:a:b:c', '1111', repeat('a', 64)) $$, 'حفظ بالبصمة');
select throws_ok($$ select public.admin_store_national_id('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000012', 'v1:d:e:f', '1111', repeat('a', 64)) $$,
  'P0001', 'conflict', 'هوية مكررة لطالبين مرفوضة');
select throws_ok($$ select public.admin_store_national_id('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000012', 'v1:d:e:f', '2222', null) $$,
  'P0001', 'validation_failed', 'لا حفظ بلا بصمة');
select lives_ok($$ select public.admin_store_national_id('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000011', null, null, null) $$,
  'D173 (يعدّل D148): المعلم يمسح الهوية بصلاحية التعديل');
select lives_ok($$ select public.admin_store_national_id('a0000000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000011', null, null, null) $$, 'ومشرف المركز يمسحها');
reset role;
select is((select national_id_hash from public.profiles where id = 'a0000000-0000-0000-0000-000000000011'), null, 'والمسح يزيل البصمة');

select * from finish();
rollback;
