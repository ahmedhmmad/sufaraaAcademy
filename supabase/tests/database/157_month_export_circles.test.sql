-- D284 / spec/122: حلقات التصدير لشهر بعينه: الموقوفة ذات البيانات تظهر، والمحذوفة لا، والصلاحية بالنطاق.
begin;
select plan(14);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.m0() returns date language sql as $$ select (date_trunc('month', current_date) - interval '1 month')::date $$;
create function pg_temp.names(p date) returns text language sql as $$
  select coalesce(string_agg(x ->> 'name', '،' order by x ->> 'name'), '') from jsonb_array_elements(public.month_export_circles(p)) x
$$;
create function pg_temp.f(p_name text, p_key text) returns text language sql as $$
  select x ->> p_key from jsonb_array_elements(public.month_export_circles(pg_temp.m0())) x where x ->> 'name' = p_name
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'محفظ سابق', 'teacher.old', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'محفظ حالي', 'teacher.new', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'نشطة', 'hifz'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'نشطة فارغة', 'hifz'),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'موقوفة', 'hifz'),
  ('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'موقوفة فارغة', 'hifz'),
  ('c1000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'محذوفة', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from, valid_to) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400, (pg_temp.m0() + interval '1 month' - interval '1 day')::date),
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004', 'main', (pg_temp.m0() + interval '1 month')::date, null);
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select '51000000-0000-0000-0000-000000000001', c, 'c0000000-0000-0000-0000-00000000000a', pg_temp.m0() + n::int, 'present', 'a0000000-0000-0000-0000-000000000003'
  from unnest(array['c1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000005']::uuid[]) with ordinality u(c, n);
update public.circles set active = false, archived_at = now() where name like 'موقوفة%';
update public.circles set active = false, archived_at = now(), deleted_at = now(), delete_reason = 'تجربة' where name = 'محذوفة';

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.names(pg_temp.m0()), 'موقوفة،نشطة،نشطة فارغة', 'النشطة كلها ومعها الموقوفة ذات البيانات، بلا المحذوفة ولا الموقوفة الفارغة');
select is(pg_temp.names((pg_temp.m0() - interval '1 month')::date), 'نشطة،نشطة فارغة', 'الموقوفة لا تظهر في شهر لا بيانات لها فيه');
select is(pg_temp.f('موقوفة', 'active'), 'false', 'والموقوفة معلَّمة');
select is(pg_temp.f('موقوفة', 'has_data'), 'true', 'ولها بيانات');
select is(pg_temp.f('نشطة فارغة', 'has_data'), 'false', 'والنشطة بلا بيانات معلَّمة');
select is(pg_temp.f('نشطة', 'teacher'), 'محفظ سابق', 'المعلم معلم الشهر المختار لا الحالي');
select is(pg_temp.f('نشطة', 'center_id'), 'c0000000-0000-0000-0000-00000000000a', 'ومعرّف المركز للتصفية');
select throws_ok('select public.month_export_circles(null)', null, 'validation_failed', 'الشهر مطلوب');
select isnt(public.get_circle_month_export('c1000000-0000-0000-0000-000000000003', pg_temp.m0()), null, 'وتقرير الموقوفة يُصدَّر');
select is(jsonb_array_length(public.list_exportable_circles()), 2, 'قائمة التطبيق كما كانت: النشطة وحدها');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.names(pg_temp.m0()), 'موقوفة،نشطة،نشطة فارغة', 'مشرف المركز يرى حلقات مركزه والموقوفة منها');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.names(pg_temp.m0()), '', 'ومشرف مركز آخر لا يرى شيئاً');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.names(pg_temp.m0()), 'نشطة', 'والمعلم حلقته وحدها');
reset role;
set local role anon;
select throws_ok('select public.month_export_circles(current_date)', '42501', null, 'ولا يستدعيها غير المسجَّل');
reset role;

select * from finish();
rollback;
