-- spec/107 (D-TBD): اختبار البرنامج الفرعي بلجنة: قالب لكل برنامج، والإنشاء بلجنة من معلمي المركز، والرصد لأي عضو.
begin;
select plan(112);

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
create function pg_temp.cand(p jsonb) returns text language sql as $$ select p::text $$;

insert into public.hifz_programs (code, name, measure) values ('extra_prog', 'برنامج موقوف', 'quran');
update public.hifz_programs set active = false where code = 'extra_prog';
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم الحلقة', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'عضو اللجنة', 'teacher.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلم ليس في اللجنة', 'teacher.x', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'معلم مركز آخر', 'teacher.o', 'staff'),
  ('a0000000-0000-0000-0000-000000000007', 'مشرف', 'super.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000014', 'طالب غير مسجّل', 'student.d', 'student'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.a', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.b', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب تثبيت', 'student.c', 'student'),
  ('a0000000-0000-0000-0000-000000000015', 'ولي أمر', 'guardian.b', 'guardian');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a');
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000015', '51000000-0000-0000-0000-000000000002', true);
insert into public.circles (id, center_id, name, type, programs) values
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'حلقة تحفيظ', 'hifz',
   array['arabic_reading', 'tathbeet', 'tajweed_improvement']);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000002', 'arabic_reading', current_date - 90),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000002', 'arabic_reading', current_date - 90),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000002', 'tathbeet', current_date - 90);

create temp table ok_cands as select
  '[{"student_id":"51000000-0000-0000-0000-000000000001","next_program":"tajweed_improvement"},
    {"student_id":"51000000-0000-0000-0000-000000000002","next_program":"tajweed_improvement"}]'::text j;
grant select on ok_cands to authenticated;

-- ---------------------------------------------------------------- القالب
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.set_program_exam_template('arabic_reading', 60, '[{"min":0,"label":"راسب"},{"min":60,"label":"جيد"},{"min":90,"label":"ممتاز"}]')$$),
  'forbidden', 'قالب البرنامج للإدارة');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select isnt(public.set_program_exam_template('tathbeet', 50, '[{"min":0,"label":"راسب"},{"min":50,"label":"ناجح"}]'), null, 'قالب للتثبيت');
select is(public.set_program_exam_template('tathbeet', 50, null), null, 'إزالة الاختبار');
select isnt(public.set_program_exam_template('arabic_reading', 60, '[{"min":0,"label":"راسب"},{"min":60,"label":"جيد"},{"min":90,"label":"ممتاز"}]'), null,
  'الإدارة تضع قالب القراءة العربية');
reset role;
select is((select exam_template_id is null from public.hifz_programs where code = 'tathbeet'), true, 'التثبيت بلا اختبار بعد الإزالة');
select is((select t.kind || ' ' || t.name || ' ' || (t.criteria ->> 'pass_mark') || ' ' || (t.criteria -> 'items' -> 0 ->> 'key')
             from public.hifz_programs h join public.evaluation_templates t on t.id = h.exam_template_id where h.code = 'arabic_reading'),
  'program_final program:arabic_reading 60 mark', 'القالب مربوط بالبرنامج');

-- قالب البرنامج يُدار من الإعدادات فقط، ولا يُستعمل لاختبار عادي (مراجعة task-3)
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_evaluation_template('قالب', 'program_final', '{"items":[{"key":"mark","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":60}', '[{"min":0,"label":"راسب"}]', null)$$),
  'validation_failed', 'لا يُنشأ قالب program_final من شاشة القوالب');
select is(pg_temp.err($$select public.upsert_evaluation_template('program:arabic_reading', 'juz_test', '{"items":[{"key":"mark","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":60}', '[{"min":0,"label":"راسب"}]', null)$$),
  'validation_failed', 'ولا يُعدَّل قالب البرنامج باسمه');
select is(pg_temp.err($$select public.set_evaluation_template_active((select exam_template_id from public.hifz_programs where code = 'arabic_reading'), false)$$),
  'invalid_state|program_template_managed_in_settings', 'ولا يُوقف من شاشة القوالب');
select is(pg_temp.err($$select public.create_exam('اختبار', 'juz_test', (select exam_template_id from public.hifz_programs where code = 'arabic_reading'), null, p_circle => 'c1000000-0000-0000-0000-000000000002')$$),
  'invalid_state|template_kind_mismatch', 'ولا يُستعمل قالب البرنامج لاختبار عادي');
reset role;

-- ---------------------------------------------------------------- الإنشاء
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000004']::uuid[])$$), 'forbidden', 'معلم لا يدرّس الحلقة لا ينشئ');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000006']::uuid[])$$), 'invalid_state|committee_not_in_center', 'عضو من مركز آخر مرفوض');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array[]::uuid[])$$), 'validation_failed|committee_required', 'اللجنة مطلوبة');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة',
  '[{"student_id":"51000000-0000-0000-0000-000000000001","next_program":"tajweed_improvement"},{"student_id":"51000000-0000-0000-0000-000000000003","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000004']::uuid[])$$), 'invalid_state|candidates_mixed_programs', 'برامج مختلفة مرفوضة');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة',
  '[{"student_id":"51000000-0000-0000-0000-000000000001","next_program":"arabic_reading"}]',
  array['a0000000-0000-0000-0000-000000000004']::uuid[])$$), 'validation_failed|next_program_invalid', 'البرنامج التالي غير الحالي');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة',
  '[{"student_id":"51000000-0000-0000-0000-000000000001","next_program":"extra_prog"}]',
  array['a0000000-0000-0000-0000-000000000004']::uuid[])$$), 'validation_failed|next_program_invalid', 'البرنامج التالي نشط (كل برامج التحفيظ في كل حلقة، D229)');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة',
  '[{"student_id":"51000000-0000-0000-0000-000000000004","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000004']::uuid[])$$), 'validation_failed|candidates_invalid', 'طالب غير مسجّل في الحلقة مرفوض');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار التثبيت',
  '[{"student_id":"51000000-0000-0000-0000-000000000003","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000004']::uuid[])$$), 'invalid_state|program_has_no_exam', 'برنامج بلا قالب');
create temp table ex as select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004']::uuid[], null,
  'e0000000-0000-0000-0000-0000000000e1') j;
select is((select j ->> 'status' || ' ' || (j ->> 'program') || ' ' || (j ->> 'kind') || ' ' || (j ->> 'candidates') from ex),
  'scoring arabic_reading program_final 2', 'الاختبار في الرصد مباشرة');
select is((select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000004']::uuid[], null, 'e0000000-0000-0000-0000-0000000000e1') ->> 'id'),
  (select j ->> 'id' from ex), 'إعادة الإرسال بالمعرّف نفسه ترجع الاختبار نفسه');
reset role;
select is((select count(*)::int from public.exam_committee where exam_id = (select (j ->> 'id')::uuid from ex)), 2, 'اللجنة عضوان');
select is((select string_agg(next_program, ',') from public.exam_candidates where exam_id = (select (j ->> 'id')::uuid from ex)),
  'tajweed_improvement,tajweed_improvement', 'البرنامج التالي لكل طالب');
grant select on ex to authenticated;

-- ---------------------------------------------------------------- الرصد
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is((select (x ->> 'program') || ' ' || (x ->> 'candidates') from jsonb_array_elements(public.my_exams_to_score(20, null) -> 'items') x),
  'arabic_reading 2', 'العضو يرى الاختبار في «بانتظار رصدي»');
select is(pg_temp.err($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex),
  '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"mark":95},"mistakes":2}]')$$),
  'validation_failed|scores_invalid', 'الدرجة فقط بلا أخطاء');
select is(pg_temp.err($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex),
  '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"mark":120}}]')$$),
  'validation_failed|score_out_of_range', 'الدرجة من 100');
create temp table sc as select public.submit_exam_scores((select (j ->> 'id')::uuid from ex),
  '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"mark":95}},
    {"student_id":"51000000-0000-0000-0000-000000000002","scores":{"mark":50}}]') j;
select is((select string_agg((x ->> 'grade') || ' ' || (x ->> 'passed'), ',' order by x ->> 'student_id') from sc, jsonb_array_elements(j) x),
  'ممتاز true,راسب false', 'العضو (غير المنشئ) يرصد، والتقدير والنجاح من القالب');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(pg_temp.err($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex),
  '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"mark":40}}]')$$), 'forbidden', 'معلم ليس في اللجنة لا يرصد');
select is((select count(*)::int from public.exams where id = (select (j ->> 'id')::uuid from ex)), 0, 'ولا يرى الاختبار');
select is(jsonb_array_length(public.my_exams_to_score(20, null) -> 'items'), 0, 'ولا يظهر في قائمته');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is((select count(*)::int from public.exams where id = (select (j ->> 'id')::uuid from ex))
        + (select count(*)::int from public.exam_committee) + (select count(*)::int from public.exam_results), 0, 'عضو مركز آخر لا يرى شيئاً');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is((select count(*)::int from public.exam_committee), 2, 'العضو يرى اللجنة');

-- ---------------------------------------------------------------- D250 متوقف
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.record_program_exam((select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), 80, null, 'tajweed_improvement')$$),
  'invalid_state|program_exam_replaced_by_committee', 'رصد D250 حلّت محله اللجنة');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.set_program_exam('arabic_reading', true, 70)$$),
  'invalid_state|program_exam_replaced_by_committee', 'تعليم D250 متوقف: القالب هو المصدر');

-- ---------------------------------------------------------------- عضوان يرصدان الطالب نفسه
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select lives_ok($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex),
  '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"mark":92},"base_version":1}]')$$, 'العضو يعدّل بنسخته');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex),
  '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"mark":70},"base_version":1}]')$$), 'stale_version', 'عضو آخر بنسخة قديمة: تعارض');
reset role;
select is((select count(*)::int || ' ' || max(total)::int from public.exam_results
            where exam_id = (select (j ->> 'id')::uuid from ex) and student_id = '51000000-0000-0000-0000-000000000001'), '1 92', 'نتيجة واحدة');

-- ---------------------------------------------------------------- الطالب لا يرى شيئاً قبل الاعتماد
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is((select count(*)::int from public.exam_results) + (select count(*)::int from public.exam_candidates)
        + (select count(*)::int from public.exams) + (select count(*)::int from public.exam_committee), 0, 'الطالب لا يرى الاختبار أثناء الرصد');

-- ---------------------------------------------------------------- عضو خرج من المركز يفقد الرصد والقراءة
reset role;
update public.center_memberships set active = false
 where user_id = 'a0000000-0000-0000-0000-000000000004' and center_id = 'c0000000-0000-0000-0000-00000000000a';
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex),
  '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"mark":99}}]')$$), 'forbidden', 'عضو خرج من المركز لا يرصد');
select is((select count(*)::int from public.exams where id = (select (j ->> 'id')::uuid from ex))
        + (select count(*)::int from public.exam_results), 0, 'ولا يقرأ');
select is(jsonb_array_length(public.my_exams_to_score(20, null) -> 'items'), 0, 'ولا يظهر في قائمته بعد الخروج');

-- ---------------------------------------------------------------- إنشاء المشرف بصلاحية exams.create، وثبات التاريخ
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is((select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار ثان',
  '[{"student_id":"51000000-0000-0000-0000-000000000002","next_program":"tathbeet"}]',
  array['a0000000-0000-0000-0000-000000000003']::uuid[]) ->> 'status'), 'scoring', 'المشرف ينشئ بصلاحية exams.create');
reset role;
select is(pg_temp.err($$update public.exams set exam_date = exam_date - 1 where id = (select (j ->> 'id')::uuid from ex)$$),
  'invalid_state|exam_core_fields_are_immutable', 'تاريخ الاختبار ثابت');

-- ================================================================ المهمة 2: الكشف والاعتماد على مستويين
reset role;
update public.center_memberships set active = true
 where user_id = 'a0000000-0000-0000-0000-000000000004' and center_id = 'c0000000-0000-0000-0000-00000000000a';
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000008', 'مدير الأكاديمية', 'director.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000009', 'مشرف مركز آخر', 'super.b', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000008', 'academy_director');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
create function pg_temp.ver(p uuid) returns int language sql security definer as $$ select version from public.exams where id = p $$;
create function pg_temp.exid(p text) returns uuid language sql security definer as $$ select id from public.exams where title = p $$;
create function pg_temp.enr(p uuid) returns uuid language sql security definer as $$ select id from public.enrollments where student_id = p $$;
create function pg_temp.prog(p uuid) returns text language sql security definer as $$ select program from public.enrollments where student_id = p $$;
create function pg_temp.cert(p_exam uuid, p_student uuid) returns uuid language sql security definer as $$
  select id from public.certificates where related_entity_id = p_exam and student_id = p_student order by created_at desc limit 1 $$;
create function pg_temp.cst(p uuid) returns text language sql security definer as $$ select status from public.certificates where id = p $$;
create function pg_temp.nt(p_user uuid, p_kind text) returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = p_user and kind = p_kind $$;
create function pg_temp.fut(p uuid) returns int language sql security definer as $$
  select count(*)::int from public.enrollment_program_periods where enrollment_id = pg_temp.enr(p) and valid_from = current_date + 30 $$;
grant execute on all functions in schema pg_temp to authenticated;
-- فترة مستقبلية مجدولة مسبقاً (D237) يجب أن تبقى
insert into public.enrollment_program_periods (enrollment_id, valid_from, program, student_id)
select id, current_date + 30, 'tathbeet', student_id from public.enrollments
 where student_id in ('51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002');

-- قواعد الإنشاء الإضافية
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000007']::uuid[])$$), 'invalid_state|committee_not_teacher', 'اللجنة من المعلمين');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000004']::uuid[], current_date + 1)$$), 'validation_failed|exam_date_future', 'لا تاريخ قادم');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000004']::uuid[], (date_trunc('month', current_date) - interval '1 day')::date)$$),
  'forbidden|backdated_exam', 'ما قبل الشهر الجاري للإدارة');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة', (select j from ok_cands)::jsonb,
  array['a0000000-0000-0000-0000-000000000004']::uuid[], current_date - 100)$$), 'validation_failed|before_enrollment', 'لا قبل بدء التسجيل');

-- إرسال الكشف
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.submit_program_exam(pg_temp.exid('اختبار ثان'), pg_temp.ver(pg_temp.exid('اختبار ثان')))$$),
  'invalid_state|results_incomplete', 'لا إرسال وفيه طالب غير مرصود');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(pg_temp.err($$select public.submit_program_exam((select (j ->> 'id')::uuid from ex), pg_temp.ver((select (j ->> 'id')::uuid from ex)))$$),
  'forbidden', 'غير العضو لا يرسل');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is((select (x ->> 'passed') || ' ' || (x ->> 'failed')
             from (select public.submit_program_exam((select (j ->> 'id')::uuid from ex), pg_temp.ver((select (j ->> 'id')::uuid from ex))) x) q),
  '1 1', 'العضو يرسل الكشف: ناجح وراسب');
reset role;
select is(pg_temp.prog('51000000-0000-0000-0000-000000000001') || ' ' || pg_temp.prog('51000000-0000-0000-0000-000000000002')
          || ' ' || pg_temp.fut('51000000-0000-0000-0000-000000000001'),
  'tajweed_improvement arabic_reading 1', 'الناجح ينتقل من تاريخ الاختبار، والراسب باقٍ، والفترة المجدولة باقية');
select is(pg_temp.cst(pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')) || ' '
          || coalesce(pg_temp.cst(pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000002')), 'none'),
  'pending_center none', 'شهادة الناجح بانتظار المشرف، ولا شهادة للراسب');
select is((select data_snapshot ->> 'program' || ' ' || (data_snapshot ->> 'grade') || ' ' || (data_snapshot ->> 'score')::numeric::int || ' ' || (data_snapshot ->> 'exam_date')
             from public.certificates where id = pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')),
  'قراءة عربية ممتاز 92 ' || current_date, 'لقطة الشهادة: البرنامج والتقدير والدرجة والتاريخ');
select is(pg_temp.nt('a0000000-0000-0000-0000-000000000007', 'program_cert_center'), 1, 'المشرف يُخطر مرة');

-- المستوى الأول
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(pg_temp.err($$select public.center_approve_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')])$$),
  'forbidden|not_center_supervisor', 'مشرف مركز آخر مرفوض');
select is(jsonb_array_length(public.center_pending_certificates()), 0, 'صندوق المشرف: مشرف مركز آخر لا يرى الكشف');
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is((select count(*)::int from jsonb_array_elements(public.center_pending_certificates()) e where (e ->> 'exam_id')::uuid = (select (j ->> 'id')::uuid from ex)), 1,
  'صندوق المشرف: كشف مركزه بمعرّف الاختبار');
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
select is(pg_temp.err($$select public.approve_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')])$$),
  'no_error', 'الإدارة قبل المشرف: لا أثر');
select is(pg_temp.cst(pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')), 'pending_center', 'ما زالت عند المشرف');
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
select is((select count(*)::int from public.exam_results), 0, 'الطالب لا يرى النتيجة قبل الاعتماد');
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(public.center_approve_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')]), 1, 'المشرف يعتمد');
select is(public.center_approve_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')]), 0, 'الاعتماد المكرر بلا أثر');
reset role;
select is(pg_temp.cst(pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')) || ' '
          || (select status from public.exams where id = (select (j ->> 'id')::uuid from ex)) || ' '
          || pg_temp.nt('a0000000-0000-0000-0000-000000000008', 'certificate_pending'),
  'pending_signatures approved 1', 'تنتقل إلى الإدارة، ويُعتمد الاختبار، ويُخطر المدير مرة واحدة');
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is((select count(*)::int from public.exam_results), 0, 'ولا يراها قبل موافقة الإدارة');

-- المستوى الثاني
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
select is((select count(*)::int from jsonb_array_elements(public.certificate_approval_data() -> 'pending') e where (e ->> 'exam_id')::uuid = (select (j ->> 'id')::uuid from ex)), 1,
  'صندوق الإدارة يعيد معرّف الاختبار للتجميع');
select lives_ok($$select public.approve_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')])$$, 'المدير يوافق');
select lives_ok($$select public.approve_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')])$$, 'والموافقة المكررة');
reset role;
select is(pg_temp.cst(pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001')) || ' '
          || pg_temp.nt('a0000000-0000-0000-0000-000000000003', 'program_cert_issued'), 'rendering 1', 'مسار الإصدار، والمعلم يُخطر مرة');
select is(pg_temp.nt('a0000000-0000-0000-0000-000000000011', 'program_cert_issued'), 1, 'والطالب يُخطر بالشهادة مرة');
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is((select count(*)::int from public.exam_results), 1, 'الطالب يرى نتيجته بعد موافقة الإدارة');

-- الرفض في المستوى الأول يعيد البرنامج، ويجوز اختبار جديد
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
create temp table ex2 as select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار إعادة',
  '[{"student_id":"51000000-0000-0000-0000-000000000002","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000003']::uuid[]) j;
select lives_ok($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex2), '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"mark":80}}]')$$, 'رصد');
select lives_ok($$select public.submit_program_exam((select (j ->> 'id')::uuid from ex2), pg_temp.ver((select (j ->> 'id')::uuid from ex2)))$$, 'إرسال');
reset role;
select is(pg_temp.prog('51000000-0000-0000-0000-000000000002'), 'tajweed_improvement', 'انتقل');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار مبكر',
  '[{"student_id":"51000000-0000-0000-0000-000000000002","next_program":"arabic_reading"}]',
  array['a0000000-0000-0000-0000-000000000003']::uuid[])$$), 'invalid_state|program_certificate_pending', 'لا اختبار جديد وشهادة البرنامج معلّقة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
set local role authenticated;
select is(public.center_reject_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex2), '51000000-0000-0000-0000-000000000002')], 'الدرجة تحتاج مراجعة'), 1, 'المشرف يرفض');
reset role;
select is(pg_temp.prog('51000000-0000-0000-0000-000000000002') || ' ' || pg_temp.cst(pg_temp.cert((select (j ->> 'id')::uuid from ex2), '51000000-0000-0000-0000-000000000002'))
          || ' ' || (select cert_rejected::text from public.exam_results where exam_id = (select (j ->> 'id')::uuid from ex2))
          || ' ' || pg_temp.fut('51000000-0000-0000-0000-000000000002')
          || ' ' || (select count(*)::int from public.enrollment_program_periods where enrollment_id = pg_temp.enr('51000000-0000-0000-0000-000000000002') and program = 'tajweed_improvement')
          || ' ' || pg_temp.nt('a0000000-0000-0000-0000-000000000003', 'program_cert_rejected'),
  'arabic_reading rejected true 1 0 1', 'يعود إلى البرنامج، بلا فترة يتيمة، والمجدولة باقية، والمعلم يُخطر');

-- اختبار جديد للطالب نفسه، ثم رفض الإدارة يعيده كذلك
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table ex3 as select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار ثالث',
  '[{"student_id":"51000000-0000-0000-0000-000000000002","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000003']::uuid[]) j;
select lives_ok($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex3), '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"mark":85}}]')$$, 'اختبار جديد بعد الرفض');
select lives_ok($$select public.submit_program_exam((select (j ->> 'id')::uuid from ex3), pg_temp.ver((select (j ->> 'id')::uuid from ex3)))$$, 'وإرساله');
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(public.center_approve_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex3), '51000000-0000-0000-0000-000000000002')]), 1, 'المشرف يعتمد');
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
select lives_ok($$select public.reject_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex3), '51000000-0000-0000-0000-000000000002')], 'بيانات ناقصة')$$, 'المدير يرفض');
reset role;
select is(pg_temp.prog('51000000-0000-0000-0000-000000000002') || ' ' || pg_temp.cst(pg_temp.cert((select (j ->> 'id')::uuid from ex3), '51000000-0000-0000-0000-000000000002'))
          || ' ' || pg_temp.fut('51000000-0000-0000-0000-000000000002')
          || ' ' || (select count(*)::int from public.enrollment_program_periods where enrollment_id = pg_temp.enr('51000000-0000-0000-0000-000000000002') and program = 'tajweed_improvement'),
  'tajweed_improvement rejected 1 1', 'رفض الإدارة يبقي النتيجة وإنهاء البرنامج (لا يعيد الاختبار)');
select is(pg_temp.nt('a0000000-0000-0000-0000-000000000007', 'certificate_rejected'), 1, 'ويُخطر مشرف المركز بالرفض');
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
set local role authenticated;
select is(jsonb_array_length(public.rerequestable_certificates()), 1, 'ويظهر الطالب للمشرف لإعادة الطلب');
select is(public.rerequest_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex3), '51000000-0000-0000-0000-000000000002')]), 1, 'المشرف يعيد طلبها');
select is(jsonb_array_length(public.rerequestable_certificates()), 0, 'ولا تبقى في القائمة');
reset role;
create temp table rr3 as select id from public.certificates where related_entity_id = (select (j ->> 'id')::uuid from ex3) and status <> 'rejected';
grant select on rr3 to public;
select is((select string_agg(status, ',') from public.certificates where id in (select id from rr3)), 'pending_signatures', 'الطلب الجديد عند الإدارة مباشرة');
-- لتكمل الاختبارات التالية من برنامج القراءة: يرفضها المشرف (D253: يعود إلى برنامجه)
update public.certificates set status = 'pending_center' where id = (select id from rr3);
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(public.center_reject_certificates(array[(select id from rr3)], 'إعادة'), 1, 'رفض المشرف يعيده إلى برنامجه');
reset role;

-- فترة تبدأ يوم الاختبار نفسه: النجاح يستبدلها، والرفض يعيدها لا يحذفها
reset role;
insert into public.enrollment_program_periods (enrollment_id, valid_from, program, student_id)
values (pg_temp.enr('51000000-0000-0000-0000-000000000002'), current_date, 'arabic_reading', '51000000-0000-0000-0000-000000000002')
on conflict (enrollment_id, valid_from) do update set program = excluded.program;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table ex5 as select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار خامس',
  '[{"student_id":"51000000-0000-0000-0000-000000000002","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000003']::uuid[]) j;
select lives_ok($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex5), '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"mark":80}}]')$$, 'رصد');
select lives_ok($$select public.submit_program_exam((select (j ->> 'id')::uuid from ex5), pg_temp.ver((select (j ->> 'id')::uuid from ex5)))$$, 'إرسال');
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(public.center_reject_certificates(array[pg_temp.cert((select (j ->> 'id')::uuid from ex5), '51000000-0000-0000-0000-000000000002')], 'مراجعة'), 1, 'رفض');
reset role;
select is((select string_agg(program, ',') from public.enrollment_program_periods
            where enrollment_id = pg_temp.enr('51000000-0000-0000-0000-000000000002') and valid_from = current_date)
          || ' ' || pg_temp.prog('51000000-0000-0000-0000-000000000002'),
  'arabic_reading arabic_reading', 'الفترة المستبدلة تعود كما كانت');

-- كل المختبَرين راسبون: يُعتمد الاختبار فوراً ويرى الطالب درجته
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table ex4 as select public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار رابع',
  '[{"student_id":"51000000-0000-0000-0000-000000000002","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000003']::uuid[]) j;
select lives_ok($$select public.submit_exam_scores((select (j ->> 'id')::uuid from ex4), '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"mark":30}}]')$$, 'رصد راسب');
select is((select x ->> 'passed' from (select public.submit_program_exam((select (j ->> 'id')::uuid from ex4), pg_temp.ver((select (j ->> 'id')::uuid from ex4))) x) q), '0', 'لا ناجح');
reset role;
select is((select status from public.exams where id = (select (j ->> 'id')::uuid from ex4)), 'approved', 'يُعتمد فوراً');
select is((select count(*)::int || ' ' || min(link) from public.notifications
             where user_id = 'a0000000-0000-0000-0000-000000000012' and kind = 'exam_result' and entity_id = (select (j ->> 'id')::uuid from ex4)),
  '1 /my-results', 'الراسب يُخطر بالنتيجة مرة');
select is((select count(*)::int from public.notifications
             where user_id = 'a0000000-0000-0000-0000-000000000015' and kind = 'exam_result' and entity_id = (select (j ->> 'id')::uuid from ex4)),
  1, 'وولي أمره مرة');
select pg_temp.login('a0000000-0000-0000-0000-000000000012');
set local role authenticated;
select is((select count(*)::int from public.exam_results where exam_id = (select (j ->> 'id')::uuid from ex4)), 1, 'والراسب يرى درجته');

-- ======================= spec/108: توقيع اللجنة وترتيبه، وتغيير القالب وإعادة الإصدار =======================
reset role;
insert into public.signatories (id, user_id, title) values
  ('5a000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000008', 'مدير الأكاديمية'),
  ('5a000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000007', 'مشرف المركز'),
  ('5a000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', 'المعلم');
create temp table c108 as select pg_temp.cert((select (j ->> 'id')::uuid from ex), '51000000-0000-0000-0000-000000000001') id;
grant select on c108 to public;
create function pg_temp.order108(p_committee uuid[], p_teacher boolean) returns text language sql security definer as $$
  select string_agg(x ->> 'title' || ':' || (x ->> 'name'), ' | ' order by o)
    from jsonb_array_elements(private.certificate_signers((select id from c108), array['5a000000-0000-0000-0000-000000000001']::uuid[], true, p_teacher, p_committee))
         with ordinality t(x, o) $$;
select is(pg_temp.order108(array['a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004']::uuid[], false),
  'عضو لجنة الاختبار:عضو اللجنة | عضو لجنة الاختبار:معلم الحلقة | مشرف المركز:مشرف | مدير الأكاديمية:مدير الأكاديمية',
  'spec/108: اللجنة يميناً ثم مشرف المركز ثم مدير الأكاديمية');
select is(pg_temp.order108(array['a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000005']::uuid[], true),
  'معلم الدورة:معلم الحلقة | عضو لجنة الاختبار:عضو اللجنة | مشرف المركز:مشرف | مدير الأكاديمية:مدير الأكاديمية',
  'D261: المعلم أولاً ثم من اختاره الموافق من اللجنة وحده (لا من خارجها)');
select is(pg_temp.order108('{}'::uuid[], false), 'مشرف المركز:مشرف | مدير الأكاديمية:مدير الأكاديمية', 'بلا اختيار من اللجنة: لا أعضاء');
select is((select count(*)::int from private.certificate_committee((select id from c108))), 2, 'أعضاء لجنة الشهادة من اختبارها');

-- تغيير القالب قبل الإصدار وبعده
insert into public.certificate_templates (id, name, kind, title, body, signatory_ids, active) values
  ('7a000000-0000-0000-0000-000000000001', 'قالب بديل', (select template_snapshot ->> 'kind' from public.certificates where id = (select id from c108)), 'شهادة بديلة', 'نص بديل {student}', '{}', true),
  ('7a000000-0000-0000-0000-000000000002', 'تكريم', 'honor', 'شهادة تكريم', 'نص {student}', '{}', true);
create temp table pend108 as select id from rr3;
update public.certificates set status = 'pending_signatures' where id = (select id from rr3);
grant select on pend108 to public;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.change_certificate_template(array[(select id from c108)], '7a000000-0000-0000-0000-000000000001')$$), 'forbidden', 'المعلم لا يغيّر القالب');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is(pg_temp.err($$select public.change_certificate_template(array[(select id from c108)], '7a000000-0000-0000-0000-000000000001')$$),
  'invalid_state|certificate_not_pending', 'التغيير المباشر قبل الإصدار فقط');
select is(pg_temp.err($$select public.request_certificate_reissue((select id from c108), '7a000000-0000-0000-0000-000000000001', 'تصحيح')$$),
  'invalid_state|certificate_not_issued', 'وإعادة الإصدار بعد الإصدار فقط');
reset role;
set local role service_role;
select public.admin_finalize_certificate((select id from c108), '22222222-2222-2222-2222-222222222222.pdf', repeat('a', 64), 'c2VhbA', 'k1', now());
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is(public.change_certificate_template(array[(select id from pend108)], '7a000000-0000-0000-0000-000000000002') ->> 'changed', '1', 'أي قالب نشط قبل الإصدار');
reset role;
select is((select (template_snapshot ->> 'kind') || ' ' || (template_snapshot ->> 'title') from public.certificates where id = (select id from pend108)),
  'program_completion شهادة تكريم', 'وتبقى الشهادة على نوعها بنص القالب الجديد');
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is(pg_temp.err($$select public.request_certificate_reissue((select id from c108), '7a000000-0000-0000-0000-000000000001', '')$$),
  'validation_failed', 'السبب مطلوب');
select is(public.request_certificate_reissue((select id from c108), '7a000000-0000-0000-0000-000000000001', 'تصحيح القالب') ->> 'reissue', 'true', 'طلب إعادة الإصدار');
reset role;
select is((select status || ' ' || (template_snapshot ->> 'title') from public.certificates where id = (select id from c108)), 'issued شهادة إنهاء برنامج',
  'الشهادة صادرة بقالبها حتى ينجح الرسم الجديد') ;
set local role service_role;
select is(public.admin_certificate_render_data((select id from c108)) -> 'template' ->> 'title', 'شهادة بديلة', 'الرسم بالقالب الجديد');
select is(public.admin_finalize_certificate_reissue((select id from c108), '33333333-3333-3333-3333-333333333333.pdf', repeat('b', 64), 'c2VhbDI', 'k1') ->> 'pdf_sha256',
  repeat('b', 64), 'تثبيت النسخة الجديدة');
select is((select jsonb_array_length(public.admin_verify_certificate(verify_code) -> 'previous') || ' ' || (public.admin_verify_certificate(verify_code) -> 'previous' -> 0 ->> 'pdf_sha256')
             from public.certificates where id = (select id from c108)), '1 ' || repeat('a', 64), 'صفحة التحقق تعرف الملف السابق');
reset role;
select is((select (template_snapshot ->> 'title') || ' ' || (reissue is null)::text || ' ' || jsonb_array_length(template_snapshot -> 'signatories')::text
             from public.certificates where id = (select id from c108)),
  'شهادة بديلة true ' || (select jsonb_array_length(template_snapshot -> 'signatories')::text from public.certificate_versions where certificate_id = (select id from c108)),
  'القالب الجديد بالموقّعين أنفسهم');

select * from finish();
rollback;
