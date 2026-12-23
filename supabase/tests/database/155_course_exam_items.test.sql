-- spec/120 (D282): درجة اختبار الدورة من 100 أو بنود مجموعها 100
begin;
select plan(27);

create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-0000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p text) returns text language plpgsql as $$
declare d text; m text; begin execute p; return 'ok';
exception when others then get stacked diagnostics d = pg_exception_detail, m = message_text; return m || '|' || coalesce(d::jsonb ->> 'reason', d::jsonb ->> 'permission', ''); end $$;
create function pg_temp.ex(p text) returns public.exams language sql security definer as $$ select e from public.exams e where title = p $$;
create function pg_temp.ntf(p text, k text) returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = ('a0000000-0000-0000-0000-0000000000' || p)::uuid and kind = k $$;
create function pg_temp.certs(p text) returns int language sql security definer as $$ select count(*)::int from public.certificates where status = p $$;
create function pg_temp.grade(p text) returns text language sql security definer as $$
  select data_snapshot ->> 'grade' from public.certificates where student_id = ('51000000-0000-0000-0000-0000000000' || p)::uuid and status = 'pending_signatures' $$;
create function pg_temp.sheet() returns text language sql security definer as $$ select string_agg(name, '|' order by position) from public.course_committee_members $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرفة أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلمة الدورة', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلمة ب', 'teacher.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلمة أخرى ب', 'teacher.c', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'ناجحة', 'student.a', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'راسبة', 'student.b', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'ابنة المشرفة', 'student.c', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000011', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000012', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000013', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a');
insert into public.guardian_students (guardian_id, student_id, relation) values
  ('a0000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000013', 'mother');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة', 'course');
insert into public.courses (id, circle_id, title, pass_mark) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'التأهيلية', 60)
  on conflict (circle_id) do update set id = excluded.id, pass_mark = 60;
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, start_date)
  select id, 'c1000000-0000-0000-0000-000000000001', current_date - 90 from public.students;
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000009', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":60}',
   '[{"min":90,"label":"ممتاز"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]');
insert into public.certificate_templates (id, name, kind, title, body, active) values
  ('ce000000-0000-0000-0000-000000000001', 'شهادة دورة', 'course_completion', 'شهادة', '{student} {grade}', true);

create function pg_temp.mk(t text, items text) returns text language sql as $$
  select pg_temp.err(format($q$select public.create_course_exam('c1000000-0000-0000-0000-000000000001', %L, 'course_final', null, '{a0000000-0000-0000-0000-000000000003}', '{}', now(), null, %L)$q$, t, items)) $$;
create function pg_temp.go(t text, s text) returns void language plpgsql as $$ begin perform public.set_exam_status((pg_temp.ex(t)).id, s, (pg_temp.ex(t)).version); end $$;
create function pg_temp.res(t text, st text) returns text language sql security definer as $$
  select total || '|' || grade || '|' || passed from public.exam_results where exam_id = (pg_temp.ex(t)).id and student_id = ('51000000-0000-0000-0000-0000000000' || st)::uuid $$;
create function pg_temp.band(m numeric) returns text language sql security definer as $$
  select private.compute_exam_result(private.course_exam_snapshot('course_final', null), jsonb_build_object('total', m), 0, 0) ->> 'grade' $$;
create function pg_temp.cs() returns text language sql security definer as $$
  select theory_mark || '|' || committee_grade from public.course_results where student_id = '51000000-0000-0000-0000-000000000011' $$;

set local role authenticated;
select pg_temp.login('03');
select is(pg_temp.mk('ناقص', '[{"label":"نظري","max":30},{"label":"عملي","max":60}]'), 'validation_failed|exam_items_sum', 'المجموع 90 مرفوض');
select is(pg_temp.mk('زائد', '[{"label":"نظري","max":50},{"label":"عملي","max":60}]'), 'validation_failed|exam_items_sum', 'والمجموع 110 مرفوض');
select is(pg_temp.mk('مكرر', '[{"label":"نظري","max":50},{"label":" نظري ","max":50}]'), 'validation_failed|exam_items_invalid', 'لا يتكرر اسم البند');
select is(pg_temp.mk('بلا اسم', '[{"label":" ","max":100}]'), 'validation_failed|exam_items_invalid', 'ولا بند بلا اسم');
select is(pg_temp.mk('صفر', '[{"label":"أ","max":0},{"label":"ب","max":100}]'), 'validation_failed|exam_items_invalid', 'ولا بند من صفر');
select is(pg_temp.mk('فارغ', '[]'), 'validation_failed|exam_items_invalid', 'ولا تقسيم بلا بنود');
select is(pg_temp.mk('كامل', null), 'ok', 'درجة واحدة من 100');
select is((pg_temp.ex('كامل')).template_snapshot ->> 'scheme', 'full', 'بلا قالب');
select is(pg_temp.mk('مقسم', '[{"label":"الاختبار النظري","max":30},{"label":"الاختبار العملي","max":60},{"label":"الالتزام","max":10}]'), 'ok', 'التقسيم 30 و60 و10');
select ok((pg_temp.ex('مقسم')).template_id is null and (pg_temp.ex('مقسم')).template_snapshot -> 'criteria' -> 'penalties' is null, 'بلا خصم أخطاء');
select is((select string_agg(pg_temp.band(m), '، ' order by m desc) from unnest('{100,95,94.99,90,85,80,75,70,60,59.99}'::numeric[]) m),
  'ممتاز مرتفع، ممتاز مرتفع، ممتاز، ممتاز، جيد جداً مرتفع، جيد جداً، جيد مرتفع، جيد، مقبول، راسب', 'سلّم التقدير الموحّد بحدوده');

-- التعديل قبل الرصد
select lives_ok($$select public.set_course_exam_items((pg_temp.ex('مقسم')).id, (pg_temp.ex('مقسم')).version, '[{"label":"تحريري","max":40},{"label":"شفوي","max":60}]')$$, 'المعلمة المنشئة تعدّل البنود قبل الاعتماد');
select is(pg_temp.err(format($$select public.set_course_exam_items(%L, 99, null)$$, (pg_temp.ex('مقسم')).id)), 'stale_version|', 'بفحص الإصدار');
select pg_temp.login('04');
select is(pg_temp.err(format($$select public.set_course_exam_items(%L, 1, null)$$, (pg_temp.ex('مقسم')).id)), 'forbidden|exams.create', 'وغيرها لا');
select pg_temp.login('02');
select lives_ok($$select public.review_exam((pg_temp.ex('مقسم')).id, true, (pg_temp.ex('مقسم')).version)$$, 'المشرفة تعتمد الإنشاء');
select pg_temp.login('03');
select is(pg_temp.err(format($$select public.set_course_exam_items(%L, %s, null)$$, (pg_temp.ex('مقسم')).id, (pg_temp.ex('مقسم')).version)), 'forbidden|exams.create', 'وبعده لا تعدّل المعلمة');
select pg_temp.login('02');
select lives_ok($$select public.set_course_exam_items((pg_temp.ex('مقسم')).id, (pg_temp.ex('مقسم')).version, '[{"label":"الاختبار النظري","max":30},{"label":"الاختبار العملي","max":60},{"label":"الالتزام","max":10}]')$$, 'والمشرفة تعدّل');
select pg_temp.go('مقسم', 'scheduled');
select pg_temp.go('مقسم', 'scoring');
select is(pg_temp.err(format($$select public.set_course_exam_items(%L, %s, null)$$, (pg_temp.ex('مقسم')).id, (pg_temp.ex('مقسم')).version)), 'invalid_state|exam_items_locked', 'وتُقفل بعد بدء الرصد');

-- الرصد
select pg_temp.login('03');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"i1":31,"i2":60,"i3":10}}]')$$, (pg_temp.ex('مقسم')).id)), 'validation_failed|score_out_of_range', 'لا درجة فوق عظمى البند');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"i1":30,"i2":60}}]')$$, (pg_temp.ex('مقسم')).id)), 'validation_failed|scores_invalid', 'ولا بند ناقص');
select lives_ok($$select public.submit_exam_scores((pg_temp.ex('مقسم')).id, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"i1":28.5,"i2":58,"i3":9}},{"student_id":"51000000-0000-0000-0000-000000000012","scores":{"i1":10,"i2":40,"i3":9}},{"student_id":"51000000-0000-0000-0000-000000000013","scores":{"i1":20,"i2":50,"i3":10}}]')$$, 'الرصد');
select is(pg_temp.res('مقسم', '11'), '95.50|ممتاز مرتفع|true', 'المجموع جمع البنود، والتقدير من السلّم');
select is(pg_temp.res('مقسم', '12'), '59.00|راسب|false', 'دون 60 راسب');
select pg_temp.go('مقسم', 'scored');
select pg_temp.login('02');
select lives_ok($$select public.approve_exam((pg_temp.ex('مقسم')).id, (pg_temp.ex('مقسم')).version)$$, 'الاعتماد');
select is(pg_temp.cs(), '95.50|ممتاز مرتفع', 'المجموع والتقدير في كشف الدورة');
select is(pg_temp.grade('11'), 'ممتاز مرتفع', 'والتقدير في الشهادة');
-- القالب باقٍ لمن يمرّره
select is(pg_temp.err($$select public.create_course_exam('c1000000-0000-0000-0000-000000000001', 'بقالب', 'course_final', 'e1000000-0000-0000-0000-000000000009', '{a0000000-0000-0000-0000-000000000003}')$$), 'ok', 'الإنشاء بقالب ما زال يعمل');
select * from finish();
rollback;
