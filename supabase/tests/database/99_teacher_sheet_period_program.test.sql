-- تقرير شهر مضى لطالب تغيّر برنامجه بعده (بلاغ المالك 2026-12-14): يُقارن ببرنامجه في ذلك الشهر (D237)،
-- ولا يمس برنامجه الحالي ولا الأشهر التالية.
begin;
select plan(10);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.m0() returns date language sql as $$ select date_trunc('month', current_date)::date $$;
create function pg_temp.m1() returns date language sql as $$ select (date_trunc('month', current_date) - interval '1 month')::date $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('ba000000-0000-0000-0000-000000000001', 'مركز الفترات', 'TPP', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('ba000000-0000-0000-0000-000000000002', 'مدير', 'test.tpp.admin', 'staff'),
  ('ba000000-0000-0000-0000-000000000003', 'معلم', 'test.tpp.teacher', 'staff'),
  ('ba000000-0000-0000-0000-000000000004', 'طالب غيّر برنامجه', 'test.tpp.a', 'student'),
  ('ba000000-0000-0000-0000-000000000005', 'طالب بلا تغيير', 'test.tpp.b', 'student');
insert into public.user_global_roles (user_id, role) values ('ba000000-0000-0000-0000-000000000002', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('ba000000-0000-0000-0000-000000000003', 'ba000000-0000-0000-0000-000000000001', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('ba000000-0000-0000-0000-000000000014', 'ba000000-0000-0000-0000-000000000004', 'ba000000-0000-0000-0000-000000000001'),
  ('ba000000-0000-0000-0000-000000000015', 'ba000000-0000-0000-0000-000000000005', 'ba000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, programs) values
  ('ba000000-0000-0000-0000-000000000021', 'ba000000-0000-0000-0000-000000000001', 'حلقة الفترات', 'hifz', '{hifz,arabic_reading}');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('ba000000-0000-0000-0000-000000000021', 'ba000000-0000-0000-0000-000000000003', 'main', pg_temp.m0() - interval '3 months');
insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('ba000000-0000-0000-0000-000000000014', 'ba000000-0000-0000-0000-000000000021', pg_temp.m0() - interval '3 months', 'arabic_reading'),
  ('ba000000-0000-0000-0000-000000000015', 'ba000000-0000-0000-0000-000000000021', pg_temp.m0() - interval '3 months', 'hifz');
-- الأول انتقل إلى التحفيظ من أول هذا الشهر
insert into public.enrollment_program_periods (enrollment_id, valid_from, program, student_id)
select id, pg_temp.m0(), 'hifz', student_id from public.enrollments where student_id = 'ba000000-0000-0000-0000-000000000014';
select private.sync_enrollment_program(id) from public.enrollments where student_id = 'ba000000-0000-0000-0000-000000000014';

create temp table ctx as select null::jsonb as v;
grant all on ctx to authenticated;

-- ---------------------------------------------------------------- المعلم: السياق ببرنامج الشهر الماضي
select pg_temp.login('ba000000-0000-0000-0000-000000000003');
set local role authenticated;
update ctx set v = public.teacher_sheet_context('ba000000-0000-0000-0000-000000000021', pg_temp.m1());
select is((select x ->> 'program' from ctx, jsonb_array_elements(v -> 'students') x where x ->> 'name' = 'طالب غيّر برنامجه'), 'arabic_reading', 'السياق: برنامجه في شهر التقرير');
select is((select x ->> 'program_now' from ctx, jsonb_array_elements(v -> 'students') x where x ->> 'name' = 'طالب غيّر برنامجه'), 'hifz', 'وبرنامجه اليوم');
select is((select (v ->> 'past_month')::boolean from ctx), true, 'والشهر ماضٍ');
select is((select (x ->> 'book_pages')::int from ctx, jsonb_array_elements(v -> 'circle_programs') x where x ->> 'code' = 'arabic_reading'), 42, 'وعدد صفحات كتاب البرنامج');
reset role;

-- ---------------------------------------------------------------- الإدارة ترفع الشهر الماضي
select pg_temp.login('ba000000-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok($$select public.import_teacher_month_sheet('ba000000-0000-0000-0000-000000000021', pg_temp.m1(), repeat('c', 64), 'f.xlsx', null,
  jsonb_build_array(
    jsonb_build_object('row', 11, 'student_id', 'ba000000-0000-0000-0000-000000000014', 'program', 'arabic_reading', 'reading', jsonb_build_object('from', 28, 'to', 35)),
    jsonb_build_object('row', 12, 'student_id', 'ba000000-0000-0000-0000-000000000015', 'program', 'arabic_reading', 'reading', jsonb_build_object('from', 1, 'to', 5))))$$,
  'قراءة الشهر الماضي تُحفظ ببرنامجه وقتها');
reset role;

select is((select program from public.enrollments where student_id = 'ba000000-0000-0000-0000-000000000014'), 'hifz', 'وبرنامج من غيّره باقٍ «تحفيظ»');
select is((select count(*)::int from public.student_work where student_id = 'ba000000-0000-0000-0000-000000000014' and kind = 'reading' and voided_at is null), 1, 'وقراءته في الشهر الماضي مكتوبة');
select is((select private.enrollment_program_at(id, pg_temp.m1()) from public.enrollments where student_id = 'ba000000-0000-0000-0000-000000000015'), 'arabic_reading', 'والآخر: برنامجه في الشهر الماضي من الملف');
select is((select program from public.enrollments where student_id = 'ba000000-0000-0000-0000-000000000015'), 'hifz', 'ولا يتغير برنامجه اليوم');

-- المعلم لا يعدّل برنامج شهر مضى
select pg_temp.login('ba000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_like($$select public.import_teacher_month_sheet('ba000000-0000-0000-0000-000000000021', (pg_temp.m1() - interval '1 month')::date, repeat('d', 64), 'g.xlsx', null,
  jsonb_build_array(jsonb_build_object('row', 11, 'student_id', 'ba000000-0000-0000-0000-000000000015', 'program', 'arabic_reading', 'reading', jsonb_build_object('from', 1, 'to', 5))))$$,
  '%forbidden%', 'المعلم لا يعدّل برنامج شهر مضى');
reset role;

select * from finish();
rollback;
