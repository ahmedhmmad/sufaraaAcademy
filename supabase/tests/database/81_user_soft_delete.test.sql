-- حذف مستخدم ناعم (D166): لمدير النظام فقط، لا للنفس ولا لآخر مدير
begin;
select plan(5);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'سكرتير', 'secretary.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'secretary');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.authorize_admin_action('users.delete', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000002","reason":"سبب كافٍ"}'::jsonb,
  '10000000-0000-0000-0000-000000000081') ->> 'status', 'authorized', 'المدير يفوَّض بحذف السكرتير');
select throws_ok($$select public.authorize_admin_action('users.delete', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000001","reason":"سبب كافٍ"}'::jsonb,
  '10000000-0000-0000-0000-000000000082')$$, null, null, 'لا يحذف نفسه');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.authorize_admin_action('users.delete', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000001","reason":"سبب كافٍ"}'::jsonb,
  '10000000-0000-0000-0000-000000000083')$$, null, null, 'غير المدير مرفوض');

reset role;
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000002'::uuid, 'aal1', 'users.delete', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000001","reason":"x"}'::jsonb), 'forbidden:users.delete', 'رمز الرفض');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal1', 'users.disable', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000002","reason":"سبب كافٍ"}'::jsonb), null, 'بقية العمليات تُفوَّض للأصل');

select * from finish();
rollback;
