-- spec/137 (D306): حقول تجميع «بانتظار إجرائي»، بلا تغيير في عدد السجلات ولا في من يراها
begin;
select plan(5);
create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-0000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.items(k text) returns setof jsonb language sql as $$
  select x from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = k $$;
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, must_change_password) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية', 'director', 'staff', false),
  ('a0000000-0000-0000-0000-000000000002', 'مشرفة أ', 'sup.a', 'staff', false),
  ('a0000000-0000-0000-0000-000000000003', 'معلمة', 'teacher.a', 'staff', false),
  ('a0000000-0000-0000-0000-000000000011', 'طالبة', 'student.a', 'student', false);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'academy_director');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000011', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);
insert into public.certificate_templates (id, name, kind, title, body, active) values
  ('ce000000-0000-0000-0000-000000000001', 'تكريم', 'honor', 'شهادة', '{student}', true);
set local role authenticated;
select pg_temp.login('02');
select public.request_certificate('ce000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000011', null, 'تفوق');
-- spec/141: يظهر ما أُرسل وحده، ولا يُرسل إلا شهر انتهى
select public.submit_monthly_report((b ->> 'id')::uuid, (b ->> 'version')::int) from (
  select public.build_monthly_report('c1000000-0000-0000-0000-000000000001', (date_trunc('month', current_date) - interval '1 month')::date) -> 'report' as b) x;
select is((select count(*)::int from pg_temp.items('monthly_report')), 1, 'التقرير عند مشرفة المركز');
select is((select concat_ws('/', x ->> 'center_id', x ->> 'center', x ->> 'period', x ->> 'circle_type') from pg_temp.items('monthly_report') x),
  'c0000000-0000-0000-0000-00000000000a/مركز أ/' || to_char(date_trunc('month', current_date) - interval '1 month', 'YYYY-MM') || '/hifz', 'المركز والشهر والنوع');
select is((select count(*)::int from pg_temp.items('certificate')), 0, 'ولا شهادة عندها');
select pg_temp.login('01');
select is((select count(*)::int from pg_temp.items('monthly_report')), 0, 'ولا تقرير عند مدير الأكاديمية');
select is((select concat_ws('/', x ->> 'center_id', x ->> 'center') from pg_temp.items('certificate') x),
  'c0000000-0000-0000-0000-00000000000a/مركز أ', 'الشهادة عنده بمركزها');
select * from finish();
rollback;
