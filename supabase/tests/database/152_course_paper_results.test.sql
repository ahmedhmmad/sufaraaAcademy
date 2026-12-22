-- spec/117: كشف ورقي بتقدير بلا درجة: الاعتماد والشهادة بالتقدير، وعلامة النظري باقية
begin;
select plan(17);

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
insert into public.certificate_templates (id, name, kind, title, body, active) values
  ('ce000000-0000-0000-0000-000000000001', 'شهادة دورة', 'course_completion', 'شهادة', '{student} {grade}', true);
create function pg_temp.cert(p uuid) returns text language sql security definer as $$ select data_snapshot ->> 'grade' from public.certificates where student_id = p $$;
create function pg_temp.ex() returns uuid language sql security definer as $$ select id from public.exams where course_id = 'd0000000-0000-0000-0000-000000000001' and kind = 'course_final' $$;
create function pg_temp.res(p uuid) returns public.course_results language sql security definer as $$ select r from public.course_results r where course_id = 'd0000000-0000-0000-0000-000000000001' and student_id = p $$;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select ok(not has_function_privilege('authenticated', 'private.record_paper_course_exam(uuid,text,date,uuid,jsonb)', 'execute'), 'داخلية: لا منح للمستخدمين');
select throws_ok($$select private.record_paper_course_exam('d0000000-0000-0000-0000-000000000001', 'كشف ورقي', current_date - 2, 'a0000000-0000-0000-0000-000000000003', '[{"student_id":"51000000-0000-0000-0000-000000000001","grade":" ","passed":true}]')$$, null, null, 'التقدير إلزامي');
select throws_ok($$select private.record_paper_course_exam('d0000000-0000-0000-0000-000000000001', 'كشف ورقي', current_date - 2, 'a0000000-0000-0000-0000-000000000003', '[{"student_id":"51000000-0000-0000-0000-000000000009","grade":"ممتاز","passed":true}]')$$, null, null, 'غير المسجَّل في الدورة يُرفض');
select lives_ok($$select private.record_paper_course_exam('d0000000-0000-0000-0000-000000000001', 'كشف ورقي', current_date - 2, 'a0000000-0000-0000-0000-000000000003', '[{"student_id":"51000000-0000-0000-0000-000000000001","grade":"جيد جداً مرتفع","passed":true},{"student_id":"51000000-0000-0000-0000-000000000002","grade":"غياب","passed":false},{"student_id":"51000000-0000-0000-0000-000000000003","grade":"ممتازة","passed":true}]')$$, 'إدخال الكشف بلا درجات');
select throws_ok($$select private.record_paper_course_exam('d0000000-0000-0000-0000-000000000001', 'كشف ورقي', current_date - 2, 'a0000000-0000-0000-0000-000000000003', '[{"student_id":"51000000-0000-0000-0000-000000000001","grade":"جيد جداً مرتفع","passed":true},{"student_id":"51000000-0000-0000-0000-000000000002","grade":"غياب","passed":false},{"student_id":"51000000-0000-0000-0000-000000000003","grade":"ممتازة","passed":true}]')$$, null, null, 'لا اختبار نهائي ثانٍ');
select is((select status from public.exams where id = pg_temp.ex()), 'scored', 'بانتظار اعتماد مشرف المركز');

set local role authenticated;
select lives_ok($$select public.approve_exam(pg_temp.ex(), pg_temp.ver(pg_temp.ex()))$$, 'الاعتماد');
select is(pg_temp.st('51000000-0000-0000-0000-000000000001'), 'ended', 'الناجحة بلا درجة يُنهى تسجيلها');
select is(pg_temp.st('51000000-0000-0000-0000-000000000002'), 'active', 'الغائبة تبقى مسجّلة');
select is((pg_temp.res('51000000-0000-0000-0000-000000000001')).committee_grade, 'جيد جداً مرتفع', 'تقدير اللجنة في كشف الدورة');
select is((pg_temp.res('51000000-0000-0000-0000-000000000003')).theory_mark, 50::numeric, 'علامة النظري المدخلة باقية');
select lives_ok($$select public.save_course_sheet('d0000000-0000-0000-0000-000000000001', '[{"student_id":"51000000-0000-0000-0000-000000000001","theory_mark":null,"committee_grade":"جيد جداً مرتفع"}]', '[]', null)$$, 'حفظ الكشف بعد الاعتماد');
select is((pg_temp.res('51000000-0000-0000-0000-000000000001')).source_exam_id, pg_temp.ex(), 'ولا يفصل النتيجة عن اختبارها');
select lives_ok($$select public.request_exam_certificates(pg_temp.ex(), array['51000000-0000-0000-0000-000000000001','51000000-0000-0000-0000-000000000003']::uuid[])$$, 'طلب الشهادات');
select is(pg_temp.cert('51000000-0000-0000-0000-000000000001'), 'جيد جداً مرتفع', 'الشهادة بالتقدير كما كُتب');
select is((select x ->> 'state' from jsonb_array_elements(public.course_states()) x where x ->> 'circle_id' = 'c1000000-0000-0000-0000-000000000001'), 'finished', 'الدورة منتهية');
select public.reopen_exam(pg_temp.ex(), 'تصحيح', pg_temp.ver(pg_temp.ex()));
select is((pg_temp.res('51000000-0000-0000-0000-000000000003')).theory_mark, 50::numeric, 'إعادة الفتح تُبقي علامة النظري');
select * from finish();
rollback;
