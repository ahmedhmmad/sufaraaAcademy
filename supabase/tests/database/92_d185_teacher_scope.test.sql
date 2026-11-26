-- D185 (7) و(9): جلسة تطبيق المعلم بصلاحيات المعلم وحدها، وتعطيل برامج في مقارنات لوحة الأوائل
begin;
select plan(9);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.app(p_on boolean) returns void language sql as $$
  select set_config('request.headers', case when p_on then '{"x-sufraa-role": "teacher"}' else '{}' end, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلم ومشرف', 'teach.sup', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

-- (7) معلم ومشرف معاً
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(private.has_permission('stats.read', 'c0000000-0000-0000-0000-00000000000a'), true, 'في الويب: صلاحيات المشرف قائمة');
select pg_temp.app(true);
select is(private.has_permission('stats.read', 'c0000000-0000-0000-0000-00000000000a'), false, 'في التطبيق: لا صلاحية مشرف المركز');
select is(private.session_role(), 'teacher', 'دور الجلسة من الترويسة');
select pg_temp.app(false);
select is(private.session_role(), null, 'وبلا ترويسة لا دور');
reset role;

-- المدير في التطبيق بلا دور عام
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select pg_temp.app(true);
select is(private.has_permission('settings.manage', null), false, 'مدير النظام في التطبيق بلا صلاحياته العامة');
select pg_temp.app(false);
select is(private.has_permission('settings.manage', null), true, 'وفي الويب كما هي');

-- (9) تعطيل البرامج في المقارنات
select is(pg_temp.err($$select public.set_leaderboard_programs('{"best": []}'::jsonb)$$) <> 'no_error', true, 'مقارنة غير معروفة تُرفض');
select public.set_leaderboard_programs(jsonb_build_object('new_pages', (select jsonb_agg(code) from (select code from public.hifz_programs limit 1) x)));
select is(jsonb_array_length(public.get_leaderboard(null, null, null, null, 10, null) -> 'programs_off' -> 'new_pages'), 1, 'لوحة الأوائل تحمل البرامج المعطَّلة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.set_leaderboard_programs('{}'::jsonb)$$) <> 'no_error', true, 'غير مدير النظام لا يغيّرها');

select * from finish();
rollback;
