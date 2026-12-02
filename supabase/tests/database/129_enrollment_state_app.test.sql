-- D243 / spec/100 المرحلة هـ: حالة التسجيل في كشف اليوم ولقطة التطبيق، وتغييرها دون اتصال عبر المزامنة (enrollment_state.set).
begin;
select plan(7);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.enr() returns uuid language sql as $$ select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.a', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 30);

-- الدوال المرقّعة تحمل الحقول
select ok(pg_get_functiondef('private.list_circle_day'::regproc) like '%''attendance_state'', e.attendance_state%', 'كشف اليوم يحمل الحالة');
select ok(pg_get_functiondef('private.teacher_offline_snapshot'::regproc) like '%''enrollment_id'', e.id%', 'لقطة العمل دون اتصال تحمل التسجيل');
select ok(pg_get_functiondef('private.teacher_app_students'::regproc) like '%''attendance_state'', e.attendance_state%', '«طلابي» يحمل الحالة');
select ok(pg_get_functiondef('public.teacher_app_student'::regproc) like '%''attendance_state'', e.attendance_state%', 'صفحة الطالب تحمل الحالة');

-- المزامنة: المعلم يغيّر الحالة دون اتصال (العملية تمر بـ set_enrollment_state نفسها)
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(private.sync_dispatch('enrollment_state.set', jsonb_build_object('p_enrollment', pg_temp.enr(), 'p_state', 'lapsed', 'p_reason', 'غاب طويلاً')) ->> 'changed',
  'true', 'عملية المزامنة تغيّر الحالة');
select is((select attendance_state from public.enrollments where id = pg_temp.enr()), 'lapsed', 'والحالة منقطع');
select is((select circle_id from private.sync_op_scope('enrollment_state.set', jsonb_build_object('p_enrollment', pg_temp.enr()))),
  'c1000000-0000-0000-0000-00000000000a'::uuid, 'ونطاقها حلقة التسجيل (لتوجيه المرفوض)');

select * from finish();
rollback;
