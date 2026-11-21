-- D144: أرقام الشاشة الرئيسية للمعلم لحلقاته وحدها (النشط من له عمل اليوم)، و«متابعة الخطة» لطلاب حلقاته،
-- والمقاييس تشمل حلقة المعلم ولا تشمل غيرها.
begin;
select plan(7);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب غريب', 'student.three', 'student');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة المعلم', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة غيره', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', current_date - 400);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
  select c, d, current_date - 400, '16:00', '18:00' from generate_series(1, 7) d, unnest(array['c1000000-0000-0000-0000-00000000000a'::uuid, 'c1000000-0000-0000-0000-00000000000b'::uuid]) c;
-- أعمال اليوم مباشرة (مسار التسجيل مختبر في غيره): طالب واحد عمل في حلقة المعلم، وطالب حلقة غيره
alter table public.student_work disable trigger user;
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', current_date, 'new_memorization', 8),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', current_date, 'review', 20),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000004', current_date, 'new_memorization', 40);
alter table public.student_work enable trigger user;

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
create temp table h as select public.teacher_home(null) j;
select is((select (j ->> 'enrolled')::int from h), 2, 'المسجَّلون في حلقات المعلم وحدها');
select is((select (j ->> 'active_today')::int from h), 1, 'النشط من له عمل اليوم');
select is((select (j ->> 'new_quarters')::numeric from h), 8::numeric, 'صفحات الحفظ لحلقاته وحدها');
select is((select (j ->> 'review_quarters')::numeric from h), 20::numeric, 'صفحات المراجعة');
select is(jsonb_array_length(public.teacher_plan_progress(null) -> 'students'), 2, 'متابعة الخطة لطلاب حلقاته وحدها');
select is(jsonb_array_length(public.stats_metrics(null, null, null) -> 'circles'), 1, 'المقاييس تشمل حلقته وحدها');
select is((public.stats_metrics(null, null, null) -> 'circles' -> 0 ->> 'circle'), 'حلقة المعلم', 'ولا تشمل حلقة غيره');

select * from finish();
rollback;
