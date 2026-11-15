-- D101: لمركز مشرف واحد، والتعيين الجديد يحلّ محل السابق، وتنتقل للمشرف كل صلاحيات المركز بلا مفتاح D4
begin;
select plan(28);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000c', 'مركز موقوف', 'CC', 'EG', 'EGP', 'UTC', false);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000002', 'سكرتير', 'secretary.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف عام', 'gensup.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف 1', 'sup.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف 2', 'sup.two', 'staff', true),
  ('a0000000-0000-0000-0000-000000000006', 'معلم', 'teacher.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب', 'student.one', 'student', true),
  ('a0000000-0000-0000-0000-000000000008', 'موقوف', 'staff.off', 'staff', false);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'secretary'),
  ('a0000000-0000-0000-0000-000000000003', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- ======================= من يعيّن =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(pg_temp.err($$select public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004')$$), 'forbidden', 'المعلم لا يعيّن مشرفاً');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004')$$), 'forbidden', 'ولا من لم يُعيَّن بعد');
reset role;

-- ======================= التعيين =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004') ->> 'changed')::boolean, true, 'المدير يعيّن مشرف المركز');
select is((select count(*)::int from public.center_memberships where center_id = 'c0000000-0000-0000-0000-00000000000a' and role = 'center_supervisor' and active), 1, 'مشرف واحد نشط');
select is((public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004') ->> 'changed')::boolean, false, 'تعيين المشرف الحالي نفسه: لا تغيير');
reset role;

-- ======================= نقل الصلاحيات (بلا أي إعداد) =======================
select is((select settings from public.centers where id = 'c0000000-0000-0000-0000-00000000000a'), '{}'::jsonb, 'إعدادات المركز فارغة (لا مفتاح D4)');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'users.create_student', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'ينشئ طلاباً');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'users.create_staff', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'وطاقماً');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'users.disable', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'ويعطّل الحسابات');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'staff.manage', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'ويدير الطاقم');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'circles.manage', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'والحلقات');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'students.manage', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'والطلاب');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'users.create_student', 'c0000000-0000-0000-0000-00000000000b', 'aal1'), 'لا صلاحية له في مركز آخر');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'centers.manage', 'c0000000-0000-0000-0000-00000000000a', 'aal2'), 'وتعديل بيانات المركز يبقى للإدارة');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'centers.assign_supervisor', 'c0000000-0000-0000-0000-00000000000a', 'aal2'), 'ولا يعيّن مشرفاً');

-- ======================= الاستبدال =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002', 'aal2');
set local role authenticated;
select is((public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000005') -> 'replaced' ->> 0), 'a0000000-0000-0000-0000-000000000004', 'السكرتير (موازٍ للمدير D87) يعيّن مشرفاً جديداً فيحل محل السابق');
reset role;
select is((select count(*)::int from public.center_memberships where center_id = 'c0000000-0000-0000-0000-00000000000a' and role = 'center_supervisor' and active), 1, 'ما زال مشرف واحد');
select is((select user_id from public.center_memberships where center_id = 'c0000000-0000-0000-0000-00000000000a' and role = 'center_supervisor' and active), 'a0000000-0000-0000-0000-000000000005'::uuid, 'والنشط هو الجديد');
select ok((select valid_to is not null and not active from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000004' and center_id = 'c0000000-0000-0000-0000-00000000000a' and role = 'center_supervisor'), 'وإشراف السابق مُنهى بتاريخ');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'users.create_student', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'والسابق فقد الصلاحيات');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000005', 'users.create_student', 'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'والجديد حصل عليها');

-- إعادة تعيين مشرف سابق، والمشرف العام يعيّن
select pg_temp.login('a0000000-0000-0000-0000-000000000003', 'aal2');
set local role authenticated;
select is((public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004') ->> 'changed')::boolean, true, 'المشرف العام يعيد تعيين المشرف السابق');
-- مشرف المركز أ نفسه مشرف في مركز ب أيضاً
select is((public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004') ->> 'changed')::boolean, true, 'ويجوز لشخص أن يشرف على أكثر من مركز');

-- ======================= الرفض =======================
select is(pg_temp.err($$select public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000007')$$), 'not_found', 'حساب طالب لا يُعيَّن');
select is(pg_temp.err($$select public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000008')$$), 'invalid_state|supervisor_must_be_active', 'ولا حساب موقوف');
select is(pg_temp.err($$select public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000004')$$), 'invalid_state|center_is_not_active', 'ولا لمركز موقوف');
select is(pg_temp.err($$select public.set_center_membership('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', true, null, null)$$),
  'conflict|center_already_has_supervisor', 'إضافة مشرف ثانٍ بالطريق القديم ترفض (الاستبدال عبر التعيين)');
reset role;
select is(pg_temp.err($$insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor')$$),
  'duplicate key value violates unique constraint "center_memberships_one_supervisor"', 'والفهرس الفريد يمنع الثاني حتى بالكتابة المباشرة');

select * from finish();
rollback;
