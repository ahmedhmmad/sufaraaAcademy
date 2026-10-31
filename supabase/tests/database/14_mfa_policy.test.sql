-- D77 (تَنسخ D12 و D51): المصادقة الثنائية اختيارية لكل مستخدم: لا شرط aal2 لأي صلاحية، ولا مفتاح نظام يعيدها إلزامية
begin;
select plan(13);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'permission', v_detail::jsonb -> 'fields' ->> 0) end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف عام', 'gen.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم', 'teacher.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

set local role authenticated;

-- me(): لا يُطلب MFA لصاحب دور عام ولا لغيره
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
select is((public.me() ->> 'mfa_required')::boolean, false, 'D77: المدير لا يُطلب منه MFA');
select is((public.me() ->> 'aal'), 'aal1', 'ومستوى الجلسة يُعرض كما هو (للتحقق ممن فعّلها اختيارياً)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004', 'aal1');
set local role authenticated;
select is((public.me() ->> 'mfa_required')::boolean, false, 'ولا المعلم');

-- الصلاحيات الحساسة بلا aal2
reset role;
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'settings.manage', null, 'aal1'),
  'صلاحية حساسة (settings.manage) بـ aal1');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'centers.manage', null, null),
  'وبلا مستوى مصادقة إطلاقاً');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'users.disable', null, 'aal1'),
  'المشرف العام: عملية إدارية حساسة بـ aal1');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'centers.manage', null, 'aal1'),
  'ولا يوسّع صلاحيات أحد: المعلم لا يدير المراكز');
select ok(not private.mfa_enforced(), 'mfa_enforced() ثابتة false');

-- لا مفتاح يعيد الإلزام
select ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                      where p.proname = 'set_mfa_enforcement'), 'set_mfa_enforcement محذوفة (لا إلزام على مستوى النظام)');

-- قراءة السياسة: لمن يملك settings.manage فقط، وتعلن أنها اختيارية
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
set local role authenticated;
select is((public.get_security_policy() ->> 'mfa_mode'), 'optional_per_user', 'المدير يقرأ السياسة: اختيارية لكل مستخدم');
select is((public.get_security_policy() ->> 'mfa_enforced')::boolean, false, 'وغير مفروضة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004', 'aal1');
set local role authenticated;
select is(pg_temp.err($$select public.get_security_policy()$$), 'forbidden|settings.manage', 'المعلم لا يقرأ السياسة');

-- كلمة المرور المؤقتة تبقى مقيِّدة (لم تُمس)
reset role;
update public.profiles set must_change_password = true where id = 'a0000000-0000-0000-0000-000000000001';
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'centers.read', null, 'aal2'),
  'كلمة مؤقتة: لا صلاحيات حتى مع aal2');

select * from finish();
rollback;
