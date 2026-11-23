-- D104: لوحة الأوائل بأوزان تضعها الإدارة
begin;
select plan(12);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف أ', 'sup.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب أول', 'student.one', 'student', true),
  ('a0000000-0000-0000-0000-000000000008', 'طالب ثان', 'student.two', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed', array['hifz', 'tathbeet']);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from) select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000a');
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 10),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', current_date - 10);

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select lives_ok($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4)$$, 'حفظ صفحة');
select lives_ok($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', 8)$$, 'تثبيت صفحتين');
select is((public.get_leaderboard() -> 'rows' -> 0 ->> 'name'), 'طالب أول', 'الأول بالأوزان الافتراضية (حفظ 1 > تثبيت 0.5)');
select is(pg_temp.err($$select public.set_ranking_weights('{"tathbeet_pages": 5}')$$), 'no_error', 'الإدارة تضبط الأوزان');
select is((public.get_leaderboard() -> 'rows' -> 0 ->> 'name'), 'طالب ثان', 'والترتيب يتبع الأوزان الجديدة');
-- D164: المعلم (stats.read بنطاق حلقاته) يرى طلاب حلقته، وكانت اللوحة فارغة له
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind) values ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(jsonb_array_length(public.get_leaderboard() -> 'rows'), 2, 'المعلم يرى طلاب حلقته في لوحة الأوائل (D164)');
select is(jsonb_array_length(public.get_leaderboard(null, null, null, 'hifz') -> 'rows'), 1, 'وبتصفية البرنامج');
select is(public.get_leaderboard() ->> 'circle', 'c1000000-0000-0000-0000-00000000000a', 'D165: لوحة المعلم لحلقته، وترجع حلقاته للاختيار');
select is(public.get_leaderboard(p_circle => 'c1000000-0000-0000-0000-0000000000ff') ->> 'circle', 'c1000000-0000-0000-0000-00000000000a', 'وحلقة لا يدرّسها تُستبدل بحلقته');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(pg_temp.err($$select public.set_ranking_weights('{"new_pages": 9}')$$) like 'forbidden%', true, 'مشرف المركز لا يضبط الأوزان');
select is(public.get_leaderboard() -> 'circles', 'null'::jsonb, 'D165: المشرف لوحته لمركزه بلا تقييد بحلقة');
select is(jsonb_array_length(public.get_leaderboard() -> 'rows'), 2, 'ويرى طلاب مركزه');

select * from finish();
rollback;
