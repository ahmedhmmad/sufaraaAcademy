-- D121: أرشفة الدورة بطلابها دون تفريغها، والاستعادة تعيدها كما كانت
begin;
select plan(7);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'AA', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'معلم', 'tch.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'std.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type) values ('cc000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة أحكام', 'course');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date, status) values
  ('51000000-0000-0000-0000-000000000001', 'cc000000-0000-0000-0000-000000000001', current_date - 20, 'active');

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select throws_ok($$ select public.archive_circle('cc000000-0000-0000-0000-000000000001', true) $$, 'P0001', null, 'المعلم لا يؤرشف');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select lives_ok($$ select public.archive_circle('cc000000-0000-0000-0000-000000000001', true) $$, 'المدير يؤرشف دورة فيها طلاب');
select ok((select not active and archived_at is not null from public.circles where id = 'cc000000-0000-0000-0000-000000000001'), 'مؤرشفة وغير نشطة (تختفي من القوائم والكشوف)');
select is((select status from public.enrollments where circle_id = 'cc000000-0000-0000-0000-000000000001'), 'active', 'وتسجيل الطالب باقٍ كما هو');

select lives_ok($$ select public.archive_circle('cc000000-0000-0000-0000-000000000001', false) $$, 'الاستعادة');
select ok((select active and archived_at is null from public.circles where id = 'cc000000-0000-0000-0000-000000000001'), 'عادت نشطة');
select is((select count(*)::int from public.enrollments where circle_id = 'cc000000-0000-0000-0000-000000000001' and status = 'active'), 1, 'بطالبها');

select * from finish();
rollback;
