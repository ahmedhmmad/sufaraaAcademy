-- D110: رئيس قسم الحلقات (hifz_supervisor) ومدير قسم الدورات (courses_supervisor): يريان طلاب وطاقم قسمهما فقط
-- (في كل المراكز)، ويضيفان ويعدّلان في قسمهما، ويجمعان مع مشرف المركز.
begin;
select plan(14);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'رئيس التحفيظ', 'head.hifz', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مدير الدورات', 'head.course', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم تحفيظ', 'teacher.h', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلم دورة', 'teacher.c', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب تحفيظ', 'student.h', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب دورة', 'student.c', 'student');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000b', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000b', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b', 'حلقة الفجر', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000b', 'دورة التجويد', 'course');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000005', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000b', current_date - 400);
-- طالب أنشأه رئيس التحفيظ ولم يُسجَّل بعد
-- يُنسب الإنشاء إلى الفاعل في الجلسة (trg_stamp)، فنُنشئ باسم رئيس التحفيظ
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000013', 'طالب بلا حلقة', 'student.new', 'student');
insert into public.students (id, profile_id, home_center_id, joined_at) values ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 10);

-- ======================= رئيس التحفيظ =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((select count(*)::int from public.students where id in ('51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002')), 1, 'رئيس التحفيظ يرى طالب التحفيظ لا طالب الدورة');
select is((select count(*)::int from public.students where id = '51000000-0000-0000-0000-000000000003'), 1, 'ويرى طالباً أنشأه ولم يُسجَّل بعد');
select is((select count(*)::int from public.circles), 1, 'ويرى حلقات التحفيظ فقط (في أي مركز)');
select is((select count(*)::int from public.profiles where id in ('a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000005')), 1, 'ويرى معلم التحفيظ لا معلم الدورة');
select is((select count(*)::int from public.profiles where id = 'a0000000-0000-0000-0000-000000000012'), 0, 'ولا يرى ملف طالب الدورة');
select is(pg_temp.err($$select public.get_staff_details('a0000000-0000-0000-0000-000000000005')$$), 'forbidden', 'ولا يقرأ بيانات معلم الدورة');
select is(pg_temp.err($$select public.set_student_details('51000000-0000-0000-0000-000000000002', 'تعديل', null, null, null, null, null, null, null, null, null, null)$$), 'forbidden', 'ولا يعدّل طالب الدورة');
select isnt(pg_temp.err($$select public.set_student_details('51000000-0000-0000-0000-000000000001', 'طالب تحفيظ معدَّل', null, null, null, null, null, null, null, null, null, null)$$), 'forbidden', 'ويعدّل طالب قسمه');
reset role;
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'users.create_student', 'c0000000-0000-0000-0000-00000000000b', 'aal2'), 'ويضيف طلاباً في أي مركز');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'roles.assign_global', null, 'aal2'), 'ولا يمنح أدواراً عامة');

-- ======================= مدير الدورات =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((select count(*)::int from public.students where id in ('51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002')), 1, 'مدير الدورات يرى طالب الدورة لا طالب التحفيظ');
select is((select count(*)::int from public.students where id = '51000000-0000-0000-0000-000000000003'), 0, 'ولا يرى طالباً أنشأه رئيس التحفيظ');

-- ======================= الجمع مع مشرف المركز =======================
reset role;
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', current_date - 1);
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((select count(*)::int from public.students where id in ('51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002')), 2, 'مدير الدورات إن عُيِّن مشرف مركز يرى كل طلاب ذلك المركز');

-- ======================= المدير يرى الكل =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((select count(*)::int from public.students), 3, 'والمدير يرى الكل');

select * from finish();
rollback;
