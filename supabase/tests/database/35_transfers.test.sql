-- D103: نقل الطلاب بين حلقات المركز، وبين المراكز (الإدارة)، ونقل الطاقم بين المراكز (staff.transfer)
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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', true);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف أ', 'sup.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000006', 'معلم', 'teacher.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب', 'student.one', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة أ2', 'course', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000006', 'main', current_date - 5);
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a');
insert into public.enrollments (id, student_id, circle_id) values
  ('e1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a');

-- ======================= الطالب داخل المركز: مشرف المركز =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(pg_temp.err($$select public.transfer_student('51000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a')$$),
  'conflict|already_enrolled', 'لا نقل إلى الحلقة نفسها');
select is(pg_temp.err($$select public.transfer_student('51000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000c')$$),
  'invalid_state|circle_not_in_center', 'ولا إلى حلقة مركز آخر عبر هذا المسار');
select lives_ok($$select public.transfer_student('51000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b')$$,
  'مشرف المركز ينقل طالباً بين حلقات مركزه');
select is((select status from public.enrollments where id = 'e1000000-0000-0000-0000-000000000001'), 'transferred', 'التسجيل القديم «منقول»');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and circle_id = 'c1000000-0000-0000-0000-00000000000b' and status = 'active'), 1, 'وتسجيل جديد قائم');

-- ======================= الطالب بين المراكز =======================
select ok(pg_temp.err($$select public.transfer_student('51000000-0000-0000-0000-000000000001', null, null, 'c0000000-0000-0000-0000-00000000000b', 1)$$) like 'forbidden%',
  'مشرف المركز لا ينقل بين المراكز');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.transfer_student('51000000-0000-0000-0000-000000000001', null, null, 'c0000000-0000-0000-0000-00000000000b', 99)$$),
  'stale_version', 'يُشترط إصدار الطالب');
select lives_ok($$select public.transfer_student('51000000-0000-0000-0000-000000000001', null, null, 'c0000000-0000-0000-0000-00000000000b', (select version from public.students where id = '51000000-0000-0000-0000-000000000001'))$$,
  'الإدارة تنقل الطالب إلى مركز آخر');
select is((select home_center_id from public.students where id = '51000000-0000-0000-0000-000000000001'), 'c0000000-0000-0000-0000-00000000000b'::uuid, 'تغيّر مركزه الأساسي');

-- ======================= الطاقم =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select ok(pg_temp.err($$select public.transfer_staff('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b')$$) like 'forbidden%',
  'مشرف المركز لا ينقل طاقماً بين المراكز');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.transfer_staff('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b')$$),
  'invalid_state|supervisor_must_be_replaced_first', 'لا يُنقل مشرف المركز قبل استبداله');
select lives_ok($$select public.transfer_staff('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b')$$,
  'الإدارة تنقل معلماً من مركز إلى آخر');
select is((select count(*)::int from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000006' and active and center_id = 'c0000000-0000-0000-0000-00000000000b' and role = 'teacher')
  + (select count(*)::int from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000006' and active and center_id = 'c0000000-0000-0000-0000-00000000000a')
  + (select count(*)::int from public.circle_teachers where user_id = 'a0000000-0000-0000-0000-000000000006' and valid_to is null), 1,
  'عضويته نشطة في الجديد فقط وانتهى إسناده للقديم');

select * from finish();
rollback;
