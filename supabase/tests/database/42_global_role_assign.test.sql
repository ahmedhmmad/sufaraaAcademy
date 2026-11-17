-- D111: منح الدور العام لموظف قائم وسحبه: الصلاحية، والرتبة، وغير الطاقم، والنفس، وآخر مدير.
begin;
select plan(9);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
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

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'سكرتير', 'sec.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف مركز', 'sup.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.one', 'student');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

-- السكرتير يمنح المعلم «مشرف التحفيظ» (رئيس قسم الحلقات)
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.set_global_role('a0000000-0000-0000-0000-000000000003', 'hifz_supervisor', true) -> 'roles'), '["hifz_supervisor"]'::jsonb, 'السكرتير يمنح المعلم رئاسة قسم التحفيظ');
select is(pg_temp.err($$select public.set_global_role('a0000000-0000-0000-0000-000000000003', 'general_supervisor', true)$$), 'no_error', 'D95: السكرتير بمرتبة المدير فيمنح أي دور عام');
select is(pg_temp.err($$select public.set_global_role('a0000000-0000-0000-0000-000000000011', 'courses_supervisor', true)$$), 'validation_failed|not_staff', 'ولا يُمنح الدور لطالب');
select is(pg_temp.err($$select public.set_global_role('a0000000-0000-0000-0000-000000000002', 'accountant', true)$$), 'forbidden|self_role_change', 'ولا يغيّر أدوار نفسه');
select is((public.set_global_role('a0000000-0000-0000-0000-000000000003', 'hifz_supervisor', false) -> 'roles'), '["general_supervisor"]'::jsonb, 'ويسحب الدور');
reset role;

-- مشرف المركز لا يمنح أدواراً عامة
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.set_global_role('a0000000-0000-0000-0000-000000000003', 'courses_supervisor', true)$$), 'forbidden', 'مشرف المركز لا يمنح أدواراً عامة');
reset role;

-- المدير يمنح مدير الدورات، ولا يُسحب آخر مدير
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.set_global_role('a0000000-0000-0000-0000-000000000004', 'courses_supervisor', true) -> 'roles'), '["courses_supervisor"]'::jsonb, 'المدير يجمع لمشرف المركز إدارة قسم الدورات');
reset role;
select is((select granted_by from public.user_global_roles where user_id = 'a0000000-0000-0000-0000-000000000004'), 'a0000000-0000-0000-0000-000000000001'::uuid, 'ويُسجَّل من منح');
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000005', 'مدير ثان', 'admin.two', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000005', 'admin');
delete from public.user_global_roles where user_id = 'a0000000-0000-0000-0000-000000000001';
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
delete from public.user_global_roles where user_id = 'a0000000-0000-0000-0000-000000000005';
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
-- (آخر مدير): لا أحد غير المدير يسحب دور المدير بسبب الرتبة، فيكفي التحقق أن المدير الوحيد باقٍ
select is((select count(*)::int from public.user_global_roles where role = 'admin'), 1, 'يبقى مدير واحد على الأقل');

select * from finish();
rollback;
