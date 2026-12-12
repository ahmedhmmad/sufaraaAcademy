-- خطة 112 (مراجعة): اختبار تكافؤ department_student_ids (20261212000801) مع المسار القديم has_student_perm_for
begin;
select plan(14);

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c1120000-0000-0000-0000-000000000001', 'مركز القسم', 'TDS', 'EG', 'EGP', 'UTC');
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c1120000-0000-0000-0000-000000000002', 'مركز آخر', 'TDT', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('c1120000-0000-0000-0000-0000000000a1', 'مشرف دورات', 'test.dss.cs', 'staff'),
  ('c1120000-0000-0000-0000-0000000000a2', 'مشرف تحفيظ', 'test.dss.hs', 'staff'),
  ('c1120000-0000-0000-0000-0000000000a3', 'مشرف دورات وعضو مركز', 'test.dss.csm', 'staff'),
  ('c1120000-0000-0000-0000-0000000000a4', 'مدير', 'test.dss.admin', 'staff'),
  ('c1120000-0000-0000-0000-0000000000a5', 'مشرف مركز', 'test.dss.cen', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('c1120000-0000-0000-0000-0000000000a1', 'courses_supervisor'),
  ('c1120000-0000-0000-0000-0000000000a2', 'hifz_supervisor'),
  ('c1120000-0000-0000-0000-0000000000a3', 'courses_supervisor'),
  ('c1120000-0000-0000-0000-0000000000a4', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('c1120000-0000-0000-0000-0000000000a3', 'c1120000-0000-0000-0000-000000000001', 'center_supervisor'),
  ('c1120000-0000-0000-0000-0000000000a5', 'c1120000-0000-0000-0000-000000000002', 'center_supervisor');

insert into public.circles (id, center_id, name, type, programs) values
  ('c1120000-0000-0000-0000-000000000021', 'c1120000-0000-0000-0000-000000000001', 'حلقة تحفيظ', 'hifz', '{hifz}'),
  ('c1120000-0000-0000-0000-000000000022', 'c1120000-0000-0000-0000-000000000001', 'دورة', 'course', '{}');

insert into public.profiles (id, full_name, username, account_kind) values
  ('c1120000-0000-0000-0000-0000000000b1', 'طالب دورة', 'test.dss.s1', 'student'),
  ('c1120000-0000-0000-0000-0000000000b2', 'طالب تحفيظ', 'test.dss.s2', 'student'),
  ('c1120000-0000-0000-0000-0000000000b3', 'طالب الاثنين', 'test.dss.s3', 'student'),
  ('c1120000-0000-0000-0000-0000000000b4', 'طالب أنشأه مشرف الدورات', 'test.dss.s4', 'student'),
  ('c1120000-0000-0000-0000-0000000000b5', 'طالب بلا تسجيل', 'test.dss.s5', 'student'),
  ('c1120000-0000-0000-0000-0000000000b6', 'طالب تسجيله منتهٍ في دورة', 'test.dss.s6', 'student');
insert into public.students (id, profile_id, home_center_id, created_by) values
  ('c1120000-0000-0000-0000-0000000000c1', 'c1120000-0000-0000-0000-0000000000b1', 'c1120000-0000-0000-0000-000000000001', null),
  ('c1120000-0000-0000-0000-0000000000c2', 'c1120000-0000-0000-0000-0000000000b2', 'c1120000-0000-0000-0000-000000000001', null),
  ('c1120000-0000-0000-0000-0000000000c3', 'c1120000-0000-0000-0000-0000000000b3', 'c1120000-0000-0000-0000-000000000001', null),
  ('c1120000-0000-0000-0000-0000000000c4', 'c1120000-0000-0000-0000-0000000000b4', 'c1120000-0000-0000-0000-000000000001', 'c1120000-0000-0000-0000-0000000000a1'),
  ('c1120000-0000-0000-0000-0000000000c5', 'c1120000-0000-0000-0000-0000000000b5', 'c1120000-0000-0000-0000-000000000001', null),
  ('c1120000-0000-0000-0000-0000000000c6', 'c1120000-0000-0000-0000-0000000000b6', 'c1120000-0000-0000-0000-000000000001', null);
insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('c1120000-0000-0000-0000-0000000000c1', 'c1120000-0000-0000-0000-000000000022', '2026-09-01', 'hifz'),
  ('c1120000-0000-0000-0000-0000000000c2', 'c1120000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('c1120000-0000-0000-0000-0000000000c3', 'c1120000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('c1120000-0000-0000-0000-0000000000c3', 'c1120000-0000-0000-0000-000000000022', '2026-09-01', 'hifz');
insert into public.enrollments (student_id, circle_id, start_date, end_date, program, status) values
  ('c1120000-0000-0000-0000-0000000000c6', 'c1120000-0000-0000-0000-000000000022', '2026-01-01', '2026-02-01', 'hifz', 'ended');

-- المسار القديم (حقيقة مرجعية) والمسار الجديد، لمستخدم معيّن
create function pg_temp.old_ids(p_actor uuid) returns uuid[] language sql as $$
  select coalesce(array_agg(id order by id), '{}') from public.students where private.has_student_perm_for(p_actor, 'students.read', id, null)
$$;
create function pg_temp.new_ids(p_actor uuid) returns uuid[] language plpgsql as $$
declare v uuid[]; r uuid[];
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_actor, 'role', 'authenticated')::text, true);
  select coalesce(array_agg(x order by x), '{}') into v from private.department_student_ids('students.read') x;
  select coalesce(array_agg(id order by id), '{}') into r from public.students where id = any(v);
  return r;
end $$;

select is(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a1'), pg_temp.old_ids('c1120000-0000-0000-0000-0000000000a1'),
  'مشرف الدورات: department_student_ids = المسار القديم');
select is(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a2'), pg_temp.old_ids('c1120000-0000-0000-0000-0000000000a2'),
  'مشرف التحفيظ: department_student_ids = المسار القديم');
select is(cardinality(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a1')), 4,
  'مشرف الدورات يرى طالب الدورة والاثنين ومن أنشأه وصاحب التسجيل المنتهي (4)');
select ok('c1120000-0000-0000-0000-0000000000c2' <> all (pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a1')),
  'ولا يرى طالب التحفيظ وحده');
select ok('c1120000-0000-0000-0000-0000000000c4' = any (pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a1')),
  'ويرى من أنشأه بلا تسجيل');
select ok('c1120000-0000-0000-0000-0000000000c4' <> all (pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a2')),
  'ومشرف التحفيظ لا يرى طالباً أنشأه غيره بلا تسجيل');
select is(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a3'), pg_temp.old_ids('c1120000-0000-0000-0000-0000000000a3'),
  'رئيس قسم له عضوية مركز: department_student_ids = المسار القديم');
select is(cardinality(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a4')), 0, 'المدير ليس رئيس قسم: لا نتيجة من الدالة (يمر بالفرع العام)');
select is(cardinality(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a5')), 0, 'مشرف المركز ليس رئيس قسم: لا نتيجة من الدالة');

-- سحب فردي: لا يرى شيئاً
insert into public.user_permission_denials (user_id, permission, created_by) values
  ('c1120000-0000-0000-0000-0000000000a1', 'students.read', 'c1120000-0000-0000-0000-0000000000a4');
select is(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a1'), pg_temp.old_ids('c1120000-0000-0000-0000-0000000000a1'),
  'بعد السحب الفردي: department_student_ids = المسار القديم');
select is(cardinality(pg_temp.new_ids('c1120000-0000-0000-0000-0000000000a1')), 0, 'والسحب يفرغها');
delete from public.user_permission_denials where user_id = 'c1120000-0000-0000-0000-0000000000a1';

-- عبر السياسة الفعلية (RLS)
select set_config('request.jwt.claims', json_build_object('sub', 'c1120000-0000-0000-0000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select is((select count(*)::int from public.students where id::text like 'c1120000-%'), 4, 'RLS: مشرف الدورات يعدّ 4 طلاب');
reset role;
select set_config('t.expected', (select count(*)::text from public.students s where private.has_student_perm_for('c1120000-0000-0000-0000-0000000000a3', 'students.read', s.id, null) and s.id::text like 'c1120000-%'), true);
select set_config('request.jwt.claims', json_build_object('sub', 'c1120000-0000-0000-0000-0000000000a3', 'role', 'authenticated')::text, true);
set local role authenticated;
select is((select count(*)::int from public.students where id::text like 'c1120000-%'),
  current_setting('t.expected')::int,
  'RLS: رئيس القسم ذو عضوية المركز يرى ما يراه بالمسار القديم');
reset role;
select set_config('request.jwt.claims', json_build_object('sub', 'c1120000-0000-0000-0000-0000000000a4', 'role', 'authenticated')::text, true);
set local role authenticated;
select is((select count(*)::int from public.students where id::text like 'c1120000-%'), 6, 'RLS: المدير يرى الستة');
reset role;

select * from finish();
rollback;
