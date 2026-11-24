-- إزالة عضوية معلم من مركز (D166)
begin;
select plan(4);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', '{}');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف عام', 'gs.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select lives_ok($$select public.remove_staff_from_center('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a')$$, 'المدير يزيل العضوية');
reset role;
select is((select active from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000002'), false, 'العضوية منتهية');
select is((select count(*)::int from public.user_global_roles where user_id = 'a0000000-0000-0000-0000-000000000002'), 1, 'المنصب العام باقٍ');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select throws_ok($$select public.remove_staff_from_center('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a')$$, null, null, 'لا عضوية فعالة بعدها');

select * from finish();
rollback;
