-- D158 م-ب: صفحة الطالب ونموذجه في تطبيق المعلم بنطاق المعلم وحده
begin;
select plan(8);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'reason', v_detail::jsonb ->> 'permission') end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'tch.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'tch.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'stu.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب بلا رقم', 'stu.two', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة ب', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a');
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 20),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 20);
insert into public.student_details (student_id, guardian_phone) values ('51000000-0000-0000-0000-000000000001', '+970599000001');
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', d, s, 'a0000000-0000-0000-0000-000000000003'
  from (values (current_date, 'present'), (current_date - 1, 'absent')) v(d, s)
  where date_trunc('month', d) = date_trunc('month', current_date);
update public.app_settings set value = jsonb_set(value, '{enabled}', 'true') where key = 'guardian_wa';

select pg_temp.login('a0000000-0000-0000-0000-000000000004');
insert into public.student_work (student_id, circle_id, center_id, work_date, kind, quarters, entered_by, teacher_id)
  values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date, 'new_memorization', 4,
          'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table s1 as select public.teacher_app_student('51000000-0000-0000-0000-000000000001') j;
select is((select j -> 'student' ->> 'name' from s1), 'طالب', 'معلم الحلقة يفتح صفحة طالبه');
select is((select (j ->> 'month_new_quarters')::numeric from s1), 4::numeric, 'بحفظ الشهر');
select is((select j -> 'enrollments' -> 0 ->> 'circle' from s1), 'حلقة أ', 'وحلقته');
select is((select j -> 'guardian' ->> 'has_phone' from s1), 'true', 'وزر ولي الأمر');
select is((select j -> 'details' ->> 'guardian_phone' from s1) is not null or (select j -> 'details' ->> 'guardian_phone_last4' from s1) is not null, true, 'وبياناته كما في الويب');
select is((select jsonb_array_length(public.teacher_app_form_options() -> 'circles')), 1, 'النموذج: حلقاته وحدها');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select isnt(pg_temp.err($$ select public.teacher_app_student('51000000-0000-0000-0000-000000000001') $$), 'no_error', 'معلم حلقة أخرى لا يفتحها');
select is((select public.teacher_app_form_options() -> 'circles' -> 0 ->> 'name'), 'حلقة ب', 'ونموذجه بحلقته');
reset role;

select * from finish();
rollback;
