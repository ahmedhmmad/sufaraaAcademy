-- مراجعة 2026-10-31: إكمال تغيير اسم المستخدم لاسم محجوز يرفع conflict صريحاً ولا يغيّر شيئاً
-- (Admin API يعيد بريد Auth عند هذا الخطأ؛ انظر lib/server/operations.test.ts)
begin;
select plan(7);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'field' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.two', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- نيتان: اسم محجوز (لمعلم آخر)، واسم متاح
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
create temp table r_taken as select public.authorize_admin_action('users.change_username', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000003', 'username', 'teacher.two'), '10000000-0000-0000-0000-000000000001') as j;
create temp table r_free as select public.authorize_admin_action('users.change_username', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000003', 'username', 'teacher.new'), '10000000-0000-0000-0000-000000000002') as j;
reset role;

select is((private.claim_admin_intent((select (j ->> 'intent_id')::uuid from r_taken), 'a0000000-0000-0000-0000-000000000001',
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000003', 'username', 'teacher.two')) ->> 'claimed')::boolean, true, 'حجز النية');
select is(pg_temp.err(format($$select private.finish_admin_intent(%L, '{}'::jsonb)$$, (select j ->> 'intent_id' from r_taken))),
  'conflict|username', 'الإكمال لاسم محجوز: conflict لا خطأ داخلي');
select is((select username::text from public.profiles where id = 'a0000000-0000-0000-0000-000000000003'), 'teacher.one', 'والاسم لم يتغير');
select is((select status from private.admin_intents where id = (select (j ->> 'intent_id')::uuid from r_taken)), 'executing',
  'والنية لم تُختم نجاحاً (يختمها Admin API فشلاً)');
select private.fail_admin_intent((select (j ->> 'intent_id')::uuid from r_taken), '{"stage": "execute"}');
select is((select status from private.admin_intents where id = (select (j ->> 'intent_id')::uuid from r_taken)), 'failed', 'الختم بالفشل');

-- الاسم المتاح يكتمل
select private.claim_admin_intent((select (j ->> 'intent_id')::uuid from r_free), 'a0000000-0000-0000-0000-000000000001',
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000003', 'username', 'teacher.new'));
select private.finish_admin_intent((select (j ->> 'intent_id')::uuid from r_free), '{}'::jsonb);
select is((select username::text from public.profiles where id = 'a0000000-0000-0000-0000-000000000003'), 'teacher.new', 'اسم متاح: يتغير');
select is((select status from private.admin_intents where id = (select (j ->> 'intent_id')::uuid from r_free)), 'succeeded', 'وتُختم النية نجاحاً');

select * from finish();
rollback;
