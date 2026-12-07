-- spec/105: رصد درجة الاختبار من 100؛ النجاح ينهي الدورة للطالب، أو ينقله في حلقة التحفيظ إلى البرنامج التالي من تاريخ الاختبار.
begin;
select plan(22);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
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
create function pg_temp.m0() returns date language sql as $$ select date_trunc('month', current_date)::date $$;
create function pg_temp.sheet(p jsonb) returns text language sql as $$
  select 'select public.save_course_sheet(''d0000000-0000-0000-0000-000000000001'', ''' || p::text || ''', ''[]'')'
$$;
create function pg_temp.hz() returns uuid language sql security definer as $$
  select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000003' $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب ناجح', 'student.a', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب راسب', 'student.b', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب تحفيظ', 'student.c', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة القراءة العربية', 'course'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'حلقة تحفيظ', 'hifz');
insert into public.courses (id, circle_id, title, pass_mark) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'القراءة العربية', 60)
  on conflict (circle_id) do update set id = excluded.id, pass_mark = 60;
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', pg_temp.m0() - interval '3 months'),
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'main', pg_temp.m0() - interval '3 months');
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', pg_temp.m0() - interval '3 months'),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', pg_temp.m0() - interval '3 months');
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000002', 'arabic_reading', pg_temp.m0() - interval '3 months');

-- ---------------------------------------------------------------- (أ) الدورة
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err(pg_temp.sheet('[{"student_id":"51000000-0000-0000-0000-000000000001","theory_mark":120}]')),
  'validation_failed|mark_out_of_range', 'الدرجة من 100');
select is(pg_temp.err(pg_temp.sheet(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'theory_mark', 80, 'exam_date', current_date + 1)))),
  'validation_failed|exam_date_future', 'لا تاريخ اختبار قادم');
select is(pg_temp.err(pg_temp.sheet('[{"student_id":"51000000-0000-0000-0000-000000000001","theory_mark":87},
                                     {"student_id":"51000000-0000-0000-0000-000000000002","theory_mark":40}]')), 'no_error', 'المعلم يرصد');
reset role;
select is((select status || ' ' || (end_date = current_date) from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'),
  'ended true', 'النجاح ينهي التسجيل بتاريخ الاختبار');
select is((select status from public.enrollments where student_id = '51000000-0000-0000-0000-000000000002'), 'active', 'الراسب يبقى مسجّلاً');
select is((select exam_date from public.course_results where student_id = '51000000-0000-0000-0000-000000000002'), current_date, 'تاريخ الاختبار اليوم افتراضياً');
set local role authenticated;
create temp table sh as select public.get_course_sheet('d0000000-0000-0000-0000-000000000001') j;
select is((select jsonb_array_length(j -> 'students') from sh), 2, 'الناجح يبقى في الكشف');
select is((select x ->> 'passed' || ' ' || (x ->> 'enrolled') from sh, jsonb_array_elements(j -> 'students') x where x ->> 'id' = '51000000-0000-0000-0000-000000000001'),
  'true false', 'ناجح وغير مسجّل');
reset role;
select is((select source || ' ' || reason from public.enrollment_state_log where student_id = '51000000-0000-0000-0000-000000000001'),
  'exam أنهى الدورة بنجاح', 'سجل الحالة يذكر الاختبار');
set local role authenticated;
select is(pg_temp.err(pg_temp.sheet('[{"student_id":"51000000-0000-0000-0000-000000000002","theory_mark":75}]')), 'no_error', 'الإعادة');
reset role;
select is((select status from public.enrollments where student_id = '51000000-0000-0000-0000-000000000002'), 'ended', 'النجاح في الإعادة ينهي التسجيل');
set local role authenticated;
select is(pg_temp.err(pg_temp.sheet('[{"student_id":"51000000-0000-0000-0000-000000000001","theory_mark":50}]')),
  'forbidden|reopen_passed_student', 'تحويل ناجح إلى راسب للإدارة وحدها');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err(pg_temp.sheet('[{"student_id":"51000000-0000-0000-0000-000000000001","theory_mark":50}]')), 'no_error', 'الإدارة تصحّح');
reset role;
select is((select status from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), 'active', 'ويعود مسجّلاً');
set local role authenticated;

-- ---------------------------------------------------------------- (ب) التحفيظ
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.record_program_exam(pg_temp.hz(), 80, null, 'tajweed_improvement')$$),
  'invalid_state|program_has_no_exam', 'لا اختبار لبرنامج غير معلَّم');
select is(pg_temp.err($$select public.set_program_exam('arabic_reading', true, 70)$$), 'forbidden', 'تعليم البرنامج للإدارة');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select lives_ok($$select public.set_program_exam('arabic_reading', true, 70)$$, 'الإدارة تعلّم القراءة العربية بنجاح 70');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(pg_temp.err($$select public.record_program_exam(pg_temp.hz(), 80, null, 'tajweed_improvement')$$), 'forbidden', 'معلم حلقة أخرى لا يرصد');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.record_program_exam(pg_temp.hz(), 80, (pg_temp.m0() - 1), 'tajweed_improvement')$$),
  'forbidden|backdated_exam', 'المعلم لا يرصد قبل الشهر الجاري');
select is(pg_temp.err($$select public.record_program_exam(pg_temp.hz(), 80, null, null)$$),
  'validation_failed|next_program_required', 'النجاح يتطلب البرنامج التالي');
create temp table fx as select public.record_program_exam(pg_temp.hz(), 65) j;
reset role;
select is((select j ->> 'passed' from fx) || ' ' || (select program from public.enrollments where id = pg_temp.hz()),
  'false arabic_reading', 'الراسب يبقى في برنامجه');
set local role authenticated;
create temp table px as select public.record_program_exam(pg_temp.hz(), 85, null, 'tajweed_improvement') j;
reset role;
select is((select j ->> 'passed' from px)
          || ' ' || (select program from public.enrollments where id = pg_temp.hz())
          || ' ' || (select (valid_from = current_date)::text from public.enrollment_program_periods where enrollment_id = pg_temp.hz() and program = 'tajweed_improvement')
          || ' ' || jsonb_array_length(public.list_program_exams('51000000-0000-0000-0000-000000000003')),
  'true tajweed_improvement true 2', 'النجاح ينقله إلى البرنامج التالي من تاريخ الاختبار، والسجل يحفظ المحاولتين');

select * from finish();
rollback;
