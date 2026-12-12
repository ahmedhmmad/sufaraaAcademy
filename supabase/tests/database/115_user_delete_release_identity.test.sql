-- D271: الحذف الناعم يحرّر المعرّفات (يمكن الإنشاء من جديد) والاستعادة تعيدها بأدوارها وعضوياتها
begin;
select plan(12);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
-- ينفّذ عملية إدارية كاملة (تفويض ثم حجز ثم إكمال) كما يفعل الخادم
create function pg_temp.run_op(p_actor uuid, p_op text, p_payload jsonb, p_key uuid) returns void language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.login(p_actor);
  execute 'set local role authenticated';
  v_id := (public.authorize_admin_action(p_op, null, p_payload, p_key) ->> 'intent_id')::uuid;
  execute 'reset role';
  perform public.admin_claim_intent(v_id, p_actor, p_payload);
  perform public.admin_finish_intent(v_id, '{}'::jsonb);
end $$;

insert into public.centers (id, name, code, country_code, currency, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', '{}'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', '{}');
insert into public.profiles (id, full_name, username, phone, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', null, 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'موظفة', '931644025', '+962790000001', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000b', 'staff');

select pg_temp.run_op('a0000000-0000-0000-0000-000000000001', 'users.delete',
  '{"user_id":"a0000000-0000-0000-0000-000000000002","reason":"سبب كافٍ"}'::jsonb, '10000000-0000-0000-0000-000000000271');

select isnt((select username::text from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), '931644025', 'اسم الدخول حُرِّر');
select is((select phone from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), null, 'الجوال حُرِّر');
select is((select released_identity ->> 'username' from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), '931644025', 'الأصل محفوظ');
select is((select jsonb_array_length(released_identity -> 'memberships') from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), 2, 'العضويتان محفوظتان');

-- إعادة الإنشاء بالاسم والجوال نفسيهما لا تصطدم
select lives_ok($$insert into public.profiles (id, full_name, username, phone, account_kind)
  values ('a0000000-0000-0000-0000-000000000003', 'موظفة جديدة', '931644025', '+962790000001', 'staff')$$, 'إنشاء جديد بالمعرّفات نفسها');

-- الاستعادة مرفوضة والمعرّفات مأخوذة
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal1', 'users.restore', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000002","reason":"x"}'::jsonb), 'validation:identity_taken', 'الاستعادة ترفض إن أُخذت المعرّفات');
delete from public.profiles where id = 'a0000000-0000-0000-0000-000000000003';

select is(private.admin_op_check('a0000000-0000-0000-0000-000000000003'::uuid, 'aal1', 'users.restore', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000002","reason":"x"}'::jsonb), 'forbidden:users.restore', 'غير المدير مرفوض');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001'::uuid, 'aal1', 'users.restore', null,
  '{"user_id":"a0000000-0000-0000-0000-000000000001","reason":"x"}'::jsonb), 'forbidden:not_deleted', 'لا تُستعاد حساب فعّال');

select pg_temp.run_op('a0000000-0000-0000-0000-000000000001', 'users.restore',
  '{"user_id":"a0000000-0000-0000-0000-000000000002","reason":"سبب كافٍ"}'::jsonb, '10000000-0000-0000-0000-000000000272');

select is((select username::text from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), '931644025', 'اسم الدخول عاد');
select is((select phone from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), '+962790000001', 'الجوال عاد');
select ok((select active and archived_at is null and must_change_password from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), 'فعّال وغير مؤرشف');
select is((select count(*)::int from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000002' and active), 2, 'العضويتان عادتا');

select * from finish();
rollback;
