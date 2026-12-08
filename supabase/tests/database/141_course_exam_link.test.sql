-- spec/109: اعتماد «نهائي دورة» يكتب الدرجة في الكشف وينهي تسجيل الناجح (بحكم اللجنة)، وإعادة الفتح تعكسه.
begin;
select plan(12);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.st(p uuid) returns text language sql security definer as $$
  select status from public.enrollments where student_id = p and circle_id = 'c1000000-0000-0000-0000-000000000001' order by created_at desc limit 1 $$;
create function pg_temp.ver(p uuid) returns int language sql security definer as $$ select version from public.exams where id = p $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'ناجح', 'student.a', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'راسب', 'student.b', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'ثالث', 'student.c', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة', 'course');
insert into public.courses (id, circle_id, title, pass_mark) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'القراءة العربية', 60)
  on conflict (circle_id) do update set id = excluded.id, pass_mark = 60;
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', current_date - 90),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', current_date - 90),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000001', current_date - 90);
-- الثالث له درجة كشف سابقة (50) تحلّ محلها نتيجة الاختبار
insert into public.course_results (course_id, student_id, theory_mark, exam_date) values
  ('d0000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000003', 50, current_date - 5);
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000009', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":50}',
   '[{"min":90,"label":"ممتاز"},{"min":50,"label":"مقبول"},{"min":0,"label":"راسب"}]');
insert into public.exams (id, title, kind, template_id, template_snapshot, circle_id, center_id, course_id, examiner_id, status, scheduled_at) values
  ('ee000000-0000-0000-0000-000000000001', 'نهائي القراءة', 'course_final', 'e1000000-0000-0000-0000-000000000009', '{}',
   'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'd0000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000003', 'scored', (current_date - 2)::timestamptz),
  ('ee000000-0000-0000-0000-000000000002', 'جزئي', 'course_test', 'e1000000-0000-0000-0000-000000000009', '{}',
   'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'd0000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000003', 'scored', null);
insert into public.exam_candidates (exam_id, student_id) values
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001'),
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002'),
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000003'),
  ('ee000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000002');
-- الثالث 55: دون درجة نجاح الدورة (60) لكن اللجنة أنجحته بقالبها (50): حكم اللجنة نافذ (س1)
insert into public.exam_results (exam_id, student_id, center_id, scores, total, grade, passed, entered_by) values
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '{}', 88, 'جيد جداً', true, 'a0000000-0000-0000-0000-000000000003'),
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '{}', 30, 'راسب', false, 'a0000000-0000-0000-0000-000000000003'),
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', '{}', 55, 'مقبول', true, 'a0000000-0000-0000-0000-000000000003'),
  ('ee000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '{}', 99, 'ممتاز', true, 'a0000000-0000-0000-0000-000000000003');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select lives_ok($$select public.approve_exam('ee000000-0000-0000-0000-000000000002', pg_temp.ver('ee000000-0000-0000-0000-000000000002'))$$, 'اعتماد اختبار جزئي');
select is(pg_temp.st('51000000-0000-0000-0000-000000000002'), 'active', 'الاختبار الجزئي بلا أثر');
select lives_ok($$select public.approve_exam('ee000000-0000-0000-0000-000000000001', pg_temp.ver('ee000000-0000-0000-0000-000000000001'))$$, 'اعتماد نهائي الدورة');
select is(pg_temp.st('51000000-0000-0000-0000-000000000001'), 'ended', 'الناجح يُنهى تسجيله');
select is(pg_temp.st('51000000-0000-0000-0000-000000000002'), 'active', 'الراسب يبقى');
select is(pg_temp.st('51000000-0000-0000-0000-000000000003'), 'ended', 'حكم اللجنة نافذ ولو دون درجة نجاح الدورة');
create temp table sh as select public.get_course_sheet('d0000000-0000-0000-0000-000000000001') j;
select is((select x ->> 'theory_mark' || ' ' || (x ->> 'exam_date') || ' ' || (x ->> 'passed') || ' ' || (x ->> 'source_exam_id')
             from sh, jsonb_array_elements(j -> 'students') x where x ->> 'id' = '51000000-0000-0000-0000-000000000003'),
  '55.00 ' || (current_date - 2) || ' true ee000000-0000-0000-0000-000000000001', 'الدرجة في الكشف من الاختبار وحلّت محل السابقة');
reset role;
select is((select end_date from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), current_date - 2, 'الإنهاء بتاريخ الاختبار');

-- المعلم يعدّل درجة الأول في الكشف: تنفصل عن الاختبار فلا تمسّها إعادة الفتح
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select lives_ok($$select public.save_course_sheet('d0000000-0000-0000-0000-000000000001',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'theory_mark', 90, 'exam_date', current_date - 2)), '[]')$$, 'تعديل يدوي');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select lives_ok($$select public.reopen_exam('ee000000-0000-0000-0000-000000000001', 'خطأ في الرصد', pg_temp.ver('ee000000-0000-0000-0000-000000000001'))$$, 'إعادة فتح');
reset role;
select is(pg_temp.st('51000000-0000-0000-0000-000000000003') || ' ' || coalesce((select theory_mark::text from public.course_results where student_id = '51000000-0000-0000-0000-000000000003'), 'null'),
  'active null', 'إعادة الفتح تعيد التسجيل وتمسح درجة الاختبار');
select is(pg_temp.st('51000000-0000-0000-0000-000000000001') || ' ' || (select theory_mark::text from public.course_results where student_id = '51000000-0000-0000-0000-000000000001'),
  'ended 90.00', 'الدرجة المعدَّلة يدوياً لا تمسّها إعادة الفتح');

select * from finish();
rollback;
