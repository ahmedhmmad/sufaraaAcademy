-- D293: حذف مسودة التقرير الإداري والبدء من جديد (AC-DD1 إلى AC-DD5)
begin;
select plan(33);
create function pg_temp.login(p int) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-00000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مدير التحفيظ', 'hifz.head', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'سكرتير', 'sec.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مدير الأكاديمية', 'director.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'مدير الدورات', 'course.head', 'staff'),
  ('a0000000-0000-0000-0000-000000000007', 'مدير القسمين', 'both.head', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'secretary'), ('a0000000-0000-0000-0000-000000000005', 'academy_director'),
  ('a0000000-0000-0000-0000-000000000006', 'courses_supervisor'),
  ('a0000000-0000-0000-0000-000000000007', 'hifz_supervisor'), ('a0000000-0000-0000-0000-000000000007', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type, active, start_date) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz', true, '2026-01-01'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'دورة', 'course', true, '2026-01-01');

create temp table t (k text primary key, id uuid);
grant all on t to authenticated;
create function pg_temp.n() returns int language sql security definer as $$ select count(*)::int from public.notifications where kind = 'admin_report_printed' $$;
create function pg_temp.i(p_k text) returns uuid language sql as $$ select id from t where k = p_k $$;
create function pg_temp.g(p_k text) returns jsonb language sql as $$ select public.get_weekly_admin_report(pg_temp.i(p_k)) $$;
create function pg_temp.v(p_k text) returns int language sql as $$ select (pg_temp.g(p_k) ->> 'version')::int $$;
create function pg_temp.scopes() returns text language sql as $$ select array_to_string(public.my_weekly_report_scopes(), ',') $$;
create function pg_temp.listed() returns text language sql as $$
  select string_agg(distinct x ->> 'scope', ',' order by x ->> 'scope') from jsonb_array_elements(public.list_weekly_admin_reports()) x $$;
create function pg_temp.mk(p_k text, p_start date, p_type text, p_scope text) returns void language sql as $$
  insert into t select p_k, (public.create_weekly_admin_report(p_start, p_type, p_scope) ->> 'id')::uuid $$;
create function pg_temp.w(p_k text, p_title text) returns jsonb language sql as $$
  select public.save_weekly_admin_report(pg_temp.i(p_k), pg_temp.v(p_k), null, jsonb_build_array(jsonb_build_object('title', p_title, 'details', '', 'status', 'done')), '[{"title":"متابعة"}]', null) $$;

create function pg_temp.del(p_k text) returns text language sql as $$
  select format('select public.delete_weekly_admin_report(%L, %s)', pg_temp.i(p_k), pg_temp.v(p_k)) $$;
create function pg_temp.can(p_k text) returns text language sql as $$ select pg_temp.g(p_k) ->> 'can_delete' $$;

select pg_temp.login(1); set local role authenticated;
select pg_temp.mk('both', '2026-10-03', 'week', 'both');
select pg_temp.mk('hifz', '2026-10-03', 'week', 'hifz');
select pg_temp.mk('course', '2026-10-03', 'week', 'course');
select pg_temp.w('hifz', 'عمل قديم');
select public.set_weekly_admin_facts(pg_temp.i('hifz'), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"students": 9}', '{"students": 0}', null);
select is(pg_temp.can('both'), 'true', 'الإدارة تحذف «كلاهما»');
select is(pg_temp.g('hifz') ->> 'edits', '1', 'ويظهر عدد الأرقام المعدّلة');
select is((select x ->> 'edits' from jsonb_array_elements(public.list_weekly_admin_reports()) x where x ->> 'id' = pg_temp.i('hifz')::text), '1', 'وفي القائمة كذلك');
select is((select count(*)::int from jsonb_array_elements(public.list_weekly_admin_reports()) x where x ? 'version' and x ? 'facts_at'), 3, 'ومعه النسخة ووقت الأرقام');

-- السكرتير يُعدّ ولا يحذف
reset role; select pg_temp.login(3); set local role authenticated;
select is(pg_temp.can('hifz'), 'false', 'السكرتير: لا زر');
select throws_ok(pg_temp.del('hifz'), 'P0001', 'forbidden', 'ولا يحذف');
select throws_ok(format('select public.restart_weekly_admin_report(%L, %s)', pg_temp.i('hifz'), pg_temp.v('hifz')), 'P0001', 'forbidden', 'ولا يبدأ من جديد');
-- المعلم
reset role; select pg_temp.login(4); set local role authenticated;
select throws_ok(format('select public.delete_weekly_admin_report(%L, 1)', pg_temp.i('hifz')), 'P0001', 'forbidden', 'والمعلم لا يحذف');

-- مدير التحفيظ: قسمه وحده
reset role; select pg_temp.login(2); set local role authenticated;
select is(pg_temp.can('hifz'), 'true', 'مدير التحفيظ يحذف تقرير التحفيظ');
select throws_ok(format('select public.delete_weekly_admin_report(%L, 1)', pg_temp.i('course')), 'P0001', 'forbidden', 'ولا تقرير الدورات');
select throws_ok(format('select public.delete_weekly_admin_report(%L, 1)', pg_temp.i('both')), 'P0001', 'forbidden', 'ولا «كلاهما»');
select throws_ok(format('select public.delete_weekly_admin_report(%L, 1)', pg_temp.i('hifz')), 'P0001', 'stale_version', 'ولا نسخة قديمة عدّلها غيره');
select throws_ok('select public.delete_weekly_admin_report(gen_random_uuid(), 1)', 'P0001', 'not_found', 'وغير الموجود');
select public.record_weekly_admin_print(pg_temp.i('hifz'));
select is(pg_temp.n(), 1, 'طبعه فأُشعر مدير الأكاديمية');

-- البدء من جديد
insert into t select 'new', (public.restart_weekly_admin_report(pg_temp.i('hifz'), pg_temp.v('hifz')) ->> 'id')::uuid;
select isnt(pg_temp.i('new'), pg_temp.i('hifz'), 'البدء من جديد: تقرير جديد');
select is(pg_temp.g('new') ->> 'week_start' || ' ' || (pg_temp.g('new') ->> 'period_type') || ' ' || (pg_temp.g('new') ->> 'scope'), '2026-10-03 week hifz', 'للفترة والنطاق نفسيهما');
select is(pg_temp.g('new') -> 'works', '[]'::jsonb, 'بلا الأعمال القديمة');
select is(pg_temp.g('new') ->> 'edits', '0', 'ولا الأرقام المعدّلة');
select ok(jsonb_array_length(pg_temp.g('new') -> 'facts') > 0, 'وأرقامه مجلوبة');
select is(pg_temp.g('new') ->> 'printed_at', null, 'وبلا طباعة سابقة');
select throws_ok(format('select public.get_weekly_admin_report(%L)', pg_temp.i('hifz')), 'P0001', 'not_found', 'والقديم حُذف');
select is(pg_temp.n(), 0, 'وإشعاره حُذف معه');
reset role;
select is((select count(*)::int from public.weekly_admin_report_facts where report_id = pg_temp.i('hifz')), 0, 'وأرقامه');
select is((select count(*)::int from public.weekly_admin_reports where week_start = '2026-10-03' and scope = 'hifz'), 1, 'والتقرير واحد للفترة');

-- مدير الدورات ومن يجمع القسمين
select pg_temp.login(6); set local role authenticated;
select is(pg_temp.can('course'), 'true', 'مدير الدورات يحذف تقرير الدورات');
select throws_ok(format('select public.delete_weekly_admin_report(%L, 1)', pg_temp.i('new')), 'P0001', 'forbidden', 'ولا تقرير التحفيظ');
reset role; select pg_temp.login(7); set local role authenticated;
select is(pg_temp.can('both'), 'true', 'ومن يجمع القسمين يحذف «كلاهما»');

-- المعتمد لا يُحذف حتى يُعاد فتحه
reset role; select pg_temp.login(5); set local role authenticated;
select pg_temp.w('course', 'عمل');
select public.approve_weekly_admin_report(pg_temp.i('course'), pg_temp.v('course'));
select is(pg_temp.can('course'), 'false', 'المعتمد: لا زر');
select throws_ok(pg_temp.del('course'), 'P0001', 'invalid_state', 'ولا يُحذف');
select public.reopen_weekly_admin_report(pg_temp.i('course'), pg_temp.v('course'), 'أُنشئ خطأً');
select lives_ok(pg_temp.del('course'), 'وبعد إعادة الفتح يُحذف');
select is(pg_temp.listed(), 'both,hifz', 'ويخرج من القائمة');
select is((public.create_weekly_admin_report('2026-10-03', 'week', 'course') ->> 'created'), 'true', 'ويُنشأ غيره للفترة نفسها');
reset role;
select ok(has_function_privilege('anon', 'public.delete_weekly_admin_report(uuid,int)', 'execute') is false, 'ولا لزائر');
select * from finish();
rollback;
