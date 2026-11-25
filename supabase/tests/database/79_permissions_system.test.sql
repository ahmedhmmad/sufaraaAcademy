-- D160: نظام الصلاحيات: منح دور وسحبه، والسحب الفردي، والشاشات، ومن يديرها، وحماية «مدير النظام».
begin;
select plan(22);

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
  ('a0000000-0000-0000-0000-000000000002', 'مدير الأكاديمية', 'ad.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'سكرتير', 'sec.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف عام', 'gs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلم', 'teacher.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'academy_director'),
  ('a0000000-0000-0000-0000-000000000003', 'secretary'),
  ('a0000000-0000-0000-0000-000000000004', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- البذرة: D159 في الجدول
select is((select count(*)::int from public.role_hidden_screens where role = 'secretary' and screen = 'students'), 0, 'D173 (يعدّل D159): السكرتير يرى شاشة الطلاب افتراضياً');

-- من لا يدير الصلاحيات
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('secretary', 'finance.read', 'revoke')$$), 'forbidden', 'المشرف العام لا يدير الصلاحيات');
select is(pg_temp.err($$select public.set_role_screen('secretary', 'finance', true)$$), 'forbidden', 'ولا الشاشات');
reset role;

-- مدير الأكاديمية يسحب من دور
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
reset role;
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000003', 'finance.read', null, 'aal2'), 'قبل السحب: السكرتير يقرأ المالية');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('secretary', 'finance.read', 'revoke', 'تجربة')$$), 'no_error', 'مدير الأكاديمية يسحب صلاحية من دور');
reset role;
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000003', 'finance.read', null, 'aal2'), 'بعد السحب: لا يقرأ المالية');
set local role authenticated;
reset role;
select ok(not (private.effective_permissions_of('a0000000-0000-0000-0000-000000000003') @> '[{"permission":"finance.read"}]'), 'ولا تظهر في صلاحياته الفعلية');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('admin', 'finance.read', 'revoke')$$), 'validation_failed|perm_role_not_editable', 'دور مدير النظام لا يُعدَّل');
-- المنح لدور
reset role;
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'role_titles.manage', null, 'aal2'), 'قبل المنح: المشرف العام لا يعدّل المسميات');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('general_supervisor', 'role_titles.manage', 'grant')$$), 'no_error', 'ويمنح صلاحية لدور');
reset role;
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'role_titles.manage', null, 'aal2'), 'بعد المنح: يعدّل المسميات');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('teacher', 'finance.read', 'grant')$$), 'validation_failed|perm_teacher_grant', 'ولا يُمنح المعلم صلاحية بنطاق المركز كله');
-- سحب من نطاق الحلقة (role_scope_allows)
select is(pg_temp.err($$select public.set_role_permission('teacher', 'recitation.write', 'revoke')$$), 'no_error', 'ويسحب من المعلم صلاحية حلقته');
reset role;
select ok(not private.role_scope_allows('teacher', 'recitation.write', 'circle'), 'فتسقط عن نطاق الحلقة');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('teacher', 'recitation.write', 'default')$$), 'no_error', 'والعودة إلى الافتراضي');
reset role;
select ok(private.role_scope_allows('teacher', 'recitation.write', 'circle'), 'تعيدها');
set local role authenticated;
reset role;

-- السحب الفردي يغلب الدور والمنحة
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.set_user_permission('a0000000-0000-0000-0000-000000000004', 'centers.read', 'deny', 'تجربة')$$), 'no_error', 'المدير يسحب صلاحية من مستخدم بعينه');
reset role;
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'centers.read', null, 'aal2'), 'فلا يملكها رغم دوره');
set local role authenticated;
select is(pg_temp.err($$select public.set_user_permission('a0000000-0000-0000-0000-000000000002', 'centers.read', 'deny')$$), 'no_error', 'ويسحب من مدير الأكاديمية');
select is(pg_temp.err($$select public.set_user_permission('a0000000-0000-0000-0000-000000000001', 'centers.read', 'deny')$$), 'validation_failed|perm_target_self', 'ولا يعدّل نفسه');
-- الشاشات للمستخدم
select is(pg_temp.err($$select public.set_user_screen('a0000000-0000-0000-0000-000000000003', 'students', 'show')$$), 'no_error', 'ويُظهر شاشة لمستخدم بعينه');
reset role;
select is((private.screen_rules_of('a0000000-0000-0000-0000-000000000003') -> 'user_screens' ->> 'students'), 'false', 'وتصل إلى قواعد شاشاته (me)');

select * from finish();
rollback;
