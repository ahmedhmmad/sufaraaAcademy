-- D120: أمير مراكز: صلاحيات مشرف المركز في مراكز مجموعته فقط، دون أن يحل محل المشرف
begin;
select plan(11);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create temp table perm as select permission from public.role_permissions where role = 'center_supervisor' and scope = 'center' and requires_setting is null and qualifier is null order by permission limit 1;
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'أبو الدرداء', 'GA', 'PS', 'ILS', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'أم الدرداء', 'GB', 'PS', 'ILS', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000c', 'مركز آخر', 'GC', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'الأمير', 'amir.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف أ الجديد', 'sup.a2', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table g as select (public.save_center_group(null, 'الدرداء', array['c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b']::uuid[]) ->> 'id')::uuid id;
select public.set_group_amir((select id from g), 'a0000000-0000-0000-0000-000000000002');

select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', (select permission from perm), 'c0000000-0000-0000-0000-00000000000a', 'aal2'), 'الأمير له صلاحية المشرف في مركز مجموعته');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', (select permission from perm), 'c0000000-0000-0000-0000-00000000000b', 'aal2'), 'وفي المركز الثاني');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', (select permission from perm), 'c0000000-0000-0000-0000-00000000000c', 'aal2'), 'ولا شيء في مركز خارجها');
select ok(exists (select 1 from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000003' and role = 'center_supervisor' and active), 'مشرف المركز باقٍ');
select is(private.actor_title('a0000000-0000-0000-0000-000000000002'), 'أمير مراكز الدرداء', 'اللقب مشتق: المسمّى + المجموعة');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'payroll.read', null, 'aal2'), 'لا يرى الرواتب افتراضياً');

-- تعيين مشرف جديد للمركز أ لا يُنهي عضوية الأمير
select public.appoint_center_supervisor('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', (select permission from perm), 'c0000000-0000-0000-0000-00000000000a', 'aal2'), 'تبديل المشرف لا يمس الأمير');

-- إزالة مركز من المجموعة تسحب الصلاحية فوراً
select public.save_center_group((select id from g), 'الدرداء', array['c0000000-0000-0000-0000-00000000000a']::uuid[]);
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', (select permission from perm), 'c0000000-0000-0000-0000-00000000000b', 'aal2'), 'المركز المُزال من المجموعة: لا صلاحية');

-- مركز في مجموعة واحدة فقط
select throws_ok($$ select public.save_center_group(null, 'مجموعة أخرى', array['c0000000-0000-0000-0000-00000000000a']::uuid[]) $$, 'P0001', null, 'المركز في مجموعة واحدة');

-- إزالة الأمير
select public.set_group_amir((select id from g), null);
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', (select permission from perm), 'c0000000-0000-0000-0000-00000000000a', 'aal2'), 'إزالة الأمير تسحب صلاحياته');
select is(private.actor_title('a0000000-0000-0000-0000-000000000002'), 'المعتمِد', 'ولا لقب له بعدها');

select * from finish();
rollback;
