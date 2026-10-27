-- D51: سياسة المصادقة الثنائية: الافتراضي مفعَّل، والتغيير للمدير بـ aal2 وسبب، والأثر على الصلاحيات الحساسة و me()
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

-- الافتراضي: مفعَّلة
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
select is((public.me() ->> 'mfa_required')::boolean, true, 'الافتراضي: MFA مطلوبة لصاحب دور عام');
select is(pg_temp.err($$select public.get_security_policy()$$), 'forbidden|settings.manage', 'قراءة السياسة بـ aal1: مرفوضة (حساسة)');

-- التغيير: aal2 وسبب
select is(pg_temp.err($$select public.set_mfa_enforcement(false, 'سبب كاف للتعطيل')$$), 'forbidden|settings.manage', 'التعطيل بـ aal1: مرفوض');
select pg_temp.login('a0000000-0000-0000-0000-000000000002', 'aal2');
select is(pg_temp.err($$select public.set_mfa_enforcement(false, 'سبب كاف للتعطيل')$$), 'forbidden|settings.manage', 'المشرف العام لا يملك settings.manage');
select pg_temp.login('a0000000-0000-0000-0000-000000000004', 'aal2');
select is(pg_temp.err($$select public.set_mfa_enforcement(false, 'سبب كاف للتعطيل')$$), 'forbidden|settings.manage', 'المعلم لا يغيّر السياسة');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
select is(pg_temp.err($$select public.set_mfa_enforcement(false, '  ')$$), 'validation_failed|reason', 'السبب إلزامي');
select is((public.get_security_policy() ->> 'mfa_enforced')::boolean, true, 'القراءة بـ aal2 تعمل');

-- التعطيل
select is((public.set_mfa_enforcement(false, 'تجربة داخلية قبل الإطلاق') ->> 'mfa_enforced')::boolean, false, 'المدير بـ aal2 يعطّل');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
select is((public.me() ->> 'mfa_required')::boolean, false, 'بعد التعطيل: لا يُطلب MFA');
reset role;
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'centers.manage', null, 'aal1'),
  'بعد التعطيل: الصلاحية الحساسة تعمل بـ aal1');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'centers.manage', null, 'aal1'),
  'التعطيل لا يمنح صلاحيات: المعلم يبقى مرفوضاً');

-- إعادة التفعيل (والمدير ما زال بـ aal1 يستطيع لأن الشرط مرفوع، ثم يسري aal2 من جديد)
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
select public.set_mfa_enforcement(true, 'إعادة التفعيل');
reset role;
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'centers.manage', null, 'aal1'),
  'بعد إعادة التفعيل: aal2 مطلوب من جديد');

reset role;
select ok((select count(*) from audit.audit_log where action = 'mfa_policy_changed') = 2, 'التغييران سُجّلا في التدقيق');

select * from finish();
rollback;
