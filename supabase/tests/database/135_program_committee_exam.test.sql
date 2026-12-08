-- spec/107 (D-TBD): اختبار البرنامج الفرعي بلجنة: قالب لكل برنامج، والإنشاء بلجنة من معلمي المركز، والرصد لأي عضو.
begin;
select plan(38);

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
  ('a0000000-0000-0000-0000-000000000013', 'طالب تثبيت', 'student.c', 'student');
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

select * from finish();
rollback;
