-- D158: دالتا قراءة تطبيق المعلم (spec/65 م-أ): الرئيسية والطلاب بنطاق المعلم وحده
begin;
select plan(11);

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
insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
  select 'c1000000-0000-0000-0000-00000000000a', extract(isodow from current_date + 1)::smallint, current_date - 30, '09:00', '10:00';
insert into public.student_work (student_id, circle_id, center_id, work_date, kind, quarters, entered_by, teacher_id)
  values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date, 'review', 2,
          'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
create temp table h as select public.teacher_app_home() j;
select is((select j -> 'home' ->> 'enrolled' from h)::int, 2, 'الرئيسية: المسجلون في حلقاته');
select is((select j -> 'next_session' ->> 'in_days' from h)::int, 1, 'الحلقة القادمة غداً');
select is((select j -> 'next_session' ->> 'time' from h), '09:00', 'بوقتها');
select is((select j ->> 'utc_offset_min' from h)::int, 0, 'فرق توقيت المركز');
select is((select jsonb_array_length(j -> 'summaries') from h), 1, 'رسالة الإنجاز لحلقته');
select is((select j -> 'summaries' -> 0 ->> 'present' from h)::int, 1, 'بالحاضرين اليوم');
select is((select j -> 'summaries' -> 0 ->> 'tathbeet_quarters' from h)::numeric, 0::numeric, 'D247: ومجموع التثبيت منفصلاً');
create temp table st as select public.teacher_app_students() j;
select is((select jsonb_array_length(j) from st), 2, 'الطلاب: طلاب حلقته');
select is((select (x ->> 'active_month')::boolean from st, jsonb_array_elements(j) x where x ->> 'name' = 'طالب'), true, 'النشاط هذا الشهر');
select is((select x -> 'guardian' ->> 'has_phone' from st, jsonb_array_elements(j) x where x ->> 'name' = 'طالب بلا رقم'), 'false', 'وحالة زر ولي الأمر');

select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is((select jsonb_array_length(public.teacher_app_students())), 0, 'معلم آخر لا يرى طلابه');

select * from finish();
rollback;
