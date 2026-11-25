-- D170 (spec/69): دوال تحويل دخول المعلمين إلى رقم الهوية (لدور الخدمة وحده، والمنفّذ مدير عام، والإدارة مستثناة).
begin;
select plan(11);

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
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف عام', 'gs.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, '+970599000001'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم مدير', 'teacher.adm', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000005', 'معلم 2', '400000002', 'staff', null, null);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'general_supervisor'),
  ('a0000000-0000-0000-0000-000000000004', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- لا يُستدعى إلا بدور الخدمة
set local role authenticated;
select is(pg_temp.err($$select public.admin_teacher_login_candidates('{}', '{}')$$), 'permission denied for function admin_teacher_login_candidates', 'المستخدم لا يقرأ المرشحين');
reset role;

set local role service_role;
select is((select count(*)::int from jsonb_array_elements(public.admin_teacher_login_candidates('{}', '{}') -> 'teachers') t
           where t ->> 'id' like 'a0000000-%'), 3, 'المرشحون: المعلمون النشطون (لا المدير ولا المشرف العام)');
select is((select (t ->> 'global_role')::boolean from jsonb_array_elements(public.admin_teacher_login_candidates('{}', '{}') -> 'teachers') t
           where t ->> 'id' = 'a0000000-0000-0000-0000-000000000004'), true, 'ومن له دور عام موسوم');
select is(public.admin_teacher_login_candidates(array['400000002', 'nobody'], '{}') -> 'usernames_taken' ->> '400000002',
  'a0000000-0000-0000-0000-000000000005', 'الأسماء المحجوزة');

select is(pg_temp.err($$select public.admin_apply_teacher_login('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('a', 64))$$), 'forbidden|actor_not_admin', 'المنفّذ مدير عام أو مدير الأكاديمية فقط');
select is(pg_temp.err($$select public.admin_apply_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004',
  '400000004', 'v1:x:y:z', '0004', repeat('b', 64))$$), 'invalid_state|has_global_role', 'الإدارة مستثناة');
select is(pg_temp.err($$select public.admin_apply_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000002',
  '400000009', 'v1:x:y:z', '0009', repeat('c', 64))$$), 'invalid_state|not_an_active_teacher', 'غير المعلم مرفوض');
select is(pg_temp.err($$select public.admin_apply_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000002', 'v1:x:y:z', '0002', repeat('d', 64))$$), 'conflict|username_taken', 'الرقم اسم مستخدم لحساب آخر');

select is(public.admin_apply_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('e', 64)) ->> 'username', '400000001', 'التطبيق');
reset role;
select results_eq($$select username, must_change_password, national_id_last4, national_id_hash from public.profiles where id = 'a0000000-0000-0000-0000-000000000003'$$,
  $$values ('400000001'::citext, true, '0001'::text, repeat('e', 64))$$, 'اسم المستخدم والرقم وإلزام التغيير');
select is((select count(*)::int from audit.audit_log where action = 'teacher_login_from_national_id' and entity_id = 'a0000000-0000-0000-0000-000000000003'
           and actor_id = 'a0000000-0000-0000-0000-000000000001'), 1, 'في التدقيق باسم المدير');

select * from finish();
rollback;
