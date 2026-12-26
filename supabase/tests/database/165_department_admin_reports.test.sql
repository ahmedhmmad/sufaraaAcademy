-- spec/129 (D291): التقارير الإدارية لمدير التحفيظ ومدير الدورات (AC-DR1 إلى AC-DR6)
begin;
select plan(67);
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

-- النطاقات بحسب الدور
select pg_temp.login(1); set local role authenticated;
select is(pg_temp.scopes(), 'both,hifz,course', 'مدير النظام: كل النطاقات');
reset role; select pg_temp.login(3); set local role authenticated;
select is(pg_temp.scopes(), 'both,hifz,course', 'والسكرتير كما كان');
reset role; select pg_temp.login(5); set local role authenticated;
select is(pg_temp.scopes(), 'both,hifz,course', 'ومدير الأكاديمية');
reset role; select pg_temp.login(2); set local role authenticated;
select is(pg_temp.scopes(), 'hifz', 'مدير التحفيظ: التحفيظ وحده');
reset role; select pg_temp.login(6); set local role authenticated;
select is(pg_temp.scopes(), 'course', 'مدير الدورات: الدورات وحدها');
reset role; select pg_temp.login(7); set local role authenticated;
select is(pg_temp.scopes(), 'both,hifz,course', 'ومن يجمع القسمين: كلاهما');
reset role; select pg_temp.login(4); set local role authenticated;
select is(pg_temp.scopes(), '', 'والمعلم: لا شيء');
select throws_ok('select public.list_weekly_admin_reports()', 'P0001', 'forbidden', 'والمعلم لا يرى القائمة');

-- تقارير الإدارة
reset role; select pg_temp.login(1); set local role authenticated;
select pg_temp.mk('wb', '2026-03-07', 'week', 'both'), pg_temp.mk('wc', '2026-03-07', 'week', 'course');
select pg_temp.w('wb', 'عمل الإدارة'), pg_temp.w('wc', 'عمل الدورات');

-- مدير التحفيظ: الدوريات الثلاث لقسمه (AC-DR1)
reset role; select pg_temp.login(2); set local role authenticated;
select lives_ok($$select pg_temp.mk('wh', '2026-03-07', 'week', 'hifz')$$, 'أسبوعي لقسمه');
select lives_ok($$select pg_temp.mk('mh', '2026-03-01', 'month', 'hifz')$$, 'وشهري');
select lives_ok($$select pg_temp.mk('yh', '2026-01-01', 'year', 'hifz')$$, 'وسنوي');
select is(pg_temp.listed(), 'hifz', 'لا يرى إلا قسمه');
select ok(not exists (select 1 from jsonb_array_elements(pg_temp.g('mh') -> 'facts') f where f ->> 'kind' <> 'hifz'), 'ولا أرقام للدورات في تقريره');
select lives_ok($$select pg_temp.w('wh', 'عمل التحفيظ')$$, 'ويكتب أعماله');
select lives_ok($$select public.refresh_weekly_admin_facts(pg_temp.i('wh'), pg_temp.v('wh'))$$, 'ويحدّث الأرقام');
select lives_ok($$select public.set_weekly_admin_facts(pg_temp.i('wh'), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"students": 9}', '{"students": 0}')$$, 'ويعدّل قيمة');
select lives_ok($$select public.set_weekly_admin_hidden(pg_temp.i('mh'), pg_temp.v('mh'), array['hifz-extra'])$$, 'ويخفي جدولاً');
select is((select string_agg(x ->> 'title', ',') from jsonb_array_elements(pg_temp.g('mh') -> 'source_works') x), 'عمل التحفيظ', 'ولا تُعرض عليه أعمال «كلاهما»');

-- الممنوع في كل دالة (AC-DR2)
select throws_ok($$select public.create_weekly_admin_report('2026-04-01', 'month', 'course')$$, 'P0001', 'forbidden', 'لا ينشئ للدورات');
select throws_ok($$select public.create_weekly_admin_report('2026-04-01', 'month', 'both')$$, 'P0001', 'forbidden', 'ولا لكليهما');
select throws_ok($$select public.create_weekly_admin_report('2026-03-07', 'week', 'both')$$, 'P0001', 'forbidden', 'ولا يصل بالإنشاء إلى تقرير موجود');
select throws_ok($$select public.create_weekly_admin_report('2026-03-01', 'month', 'all')$$, 'P0001', 'validation_failed', 'والنطاق المجهول خطأ إدخال');
create function pg_temp.blocked(p_k text, p_who text) returns setof text language plpgsql as $$
declare q text; n text;
begin
  foreach q in array array['get_weekly_admin_report($1)', 'save_weekly_admin_report($1, 1, null, ''[]'', ''[]'', null)', 'refresh_weekly_admin_facts($1, 1)',
    'set_weekly_admin_facts($1, ''course'', null, ''{}'', ''{}'')', 'set_weekly_admin_hidden($1, 1, ''{}'')', 'approve_weekly_admin_report($1, 1)',
    'reopen_weekly_admin_report($1, 1, ''سبب كاف'')', 'record_weekly_admin_print($1)'] loop
    n := split_part(q, '(', 1);
    return next throws_ok(format('select public.%s', replace(q, '$1', quote_literal(pg_temp.i(p_k)))), 'P0001', 'forbidden', p_who || ': ' || n);
  end loop;
end $$;
select pg_temp.blocked('wb', 'التحفيظ على كلاهما');
select pg_temp.blocked('wc', 'التحفيظ على الدورات');
reset role; select pg_temp.login(6); set local role authenticated;
select pg_temp.blocked('wh', 'الدورات على التحفيظ');
select is(pg_temp.listed(), 'course', 'ومدير الدورات يرى تقرير قسمه الذي أنشأته الإدارة');
select throws_ok($$select public.get_weekly_admin_report('99999999-0000-0000-0000-000000000000')$$, 'P0001', 'not_found', 'وتقرير غير موجود');

-- الاعتماد للإدارة (AC-DR3)
reset role; select pg_temp.login(2); set local role authenticated;
select is(pg_temp.g('wh') ->> 'can_approve', 'false', 'لا يُعرض عليه الاعتماد');
select throws_ok($$select public.approve_weekly_admin_report(pg_temp.i('wh'), pg_temp.v('wh'))$$, 'P0001', 'forbidden', 'ولا يعتمد تقريره');

-- الطباعة والإشعار (AC-DR4 وAC-DR5)
select is(pg_temp.g('wh') ->> 'printed_at', null, 'لم يُطبع بعد');
create temp table ver as select pg_temp.v('wh') as v;
select is(public.record_weekly_admin_print(pg_temp.i('wh')) ->> 'recorded', 'true', 'طباعة مدير القسم تُسجَّل');
select is(pg_temp.v('wh'), (select v from ver), 'ولا تغيّر نسخة التقرير');
select is(pg_temp.g('wh') ->> 'printed_by', 'مدير التحفيظ', 'ويظهر من طبعه');
select public.record_weekly_admin_print(pg_temp.i('wh'));
select is(pg_temp.n(), 1, 'وإشعار واحد ولو طُبع مرتين');
reset role;
select is((select user_id || ' ' || link || ' ' || title from public.notifications where kind = 'admin_report_printed'),
  'a0000000-0000-0000-0000-000000000005 /reports/weekly/' || pg_temp.i('wh') || ' تقرير إداري بانتظار الاعتماد', 'إلى مدير الأكاديمية وحده، ويفتح التقرير نفسه');
select pg_temp.login(5); set local role authenticated;
select is((select x ->> 'printed_stale' from jsonb_array_elements(public.list_weekly_admin_reports()) x where x ->> 'id' = pg_temp.i('wh')::text), 'false', 'وتظهر الطباعة في قائمته');
select is(public.record_weekly_admin_print(pg_temp.i('wh')) ->> 'recorded', 'false', 'وطباعة الإدارة لا تُسجَّل');
select public.refresh_weekly_admin_facts(pg_temp.i('wh'), pg_temp.v('wh'));
select is(pg_temp.g('wh') ->> 'printed_stale', 'false', 'وتحديث بلا رقم تغيّر ليس تعديلاً');
select public.set_weekly_admin_facts(pg_temp.i('wh'), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"students": 12}', '{"students": 9}');
select is(pg_temp.g('wh') ->> 'printed_stale', 'true', 'وتعديل رقم بعد الطباعة يظهر');
reset role; select pg_temp.login(2); set local role authenticated;
select public.record_weekly_admin_print(pg_temp.i('wh'));
select is(pg_temp.n(), 2, 'وطباعة النسخة المعدّلة إشعار جديد');

-- بعد الاعتماد
reset role; select pg_temp.login(5); set local role authenticated;
select is(pg_temp.g('wh') ->> 'can_approve', 'true', 'مدير الأكاديمية يعتمد');
select public.approve_weekly_admin_report(pg_temp.i('wh'), pg_temp.v('wh'));
select is(pg_temp.g('wh') ->> 'printed_stale', 'false', 'والاعتماد ليس تعديلاً');
reset role; select pg_temp.login(2); set local role authenticated;
select throws_ok($$select pg_temp.w('wh', 'بعد الاعتماد')$$, 'P0001', 'invalid_state', 'ومدير القسم لا يعدّل المعتمد');
select is(public.record_weekly_admin_print(pg_temp.i('wh')) ->> 'recorded', 'true', 'ويطبعه');
select is(pg_temp.n(), 2, 'بلا إشعار جديد');
select is(has_table_privilege('authenticated', 'public.weekly_admin_report_prints', 'select'), false, 'وجدول الطباعة لا يُقرأ مباشرة');
select * from finish();
rollback;
