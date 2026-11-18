-- D123: موظف بلا مركز ولا منصب لمن يملك إنشاء الطاقم على مستوى الأكاديمية؛ والطالب يبقى بمركز
begin;
select plan(4);
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'SA', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001', 'aal2', 'users.create', null,
  '{"kind":"staff","full_name":"سكرتير المراكز","username":"sec.centers"}'::jsonb), null, 'المدير يضيف موظفاً بلا مركز ولا منصب');
select isnt(private.admin_op_check('a0000000-0000-0000-0000-000000000002', 'aal2', 'users.create', null,
  '{"kind":"staff","full_name":"موظف","username":"stf.one"}'::jsonb), null, 'مشرف المركز لا يضيف موظفاً خارج مركزه');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001', 'aal2', 'users.create', null,
  '{"kind":"student","full_name":"طالب","username":"std.one"}'::jsonb), 'validation:center_required', 'الطالب يبقى بمركز');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001', 'aal2', 'users.create', 'c0000000-0000-0000-0000-00000000000a',
  '{"kind":"staff","full_name":"معلم","username":"tch.one","membership_role":"teacher"}'::jsonb), null, 'وبمركز ودور كما كان');
select * from finish();
rollback;
