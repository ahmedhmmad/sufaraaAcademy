-- المرحلة 4C (spec/22، D90): تقييم الدورات: الحساب (EX-3.6 = 78)، والأوزان، والحدود، والفصل، والتجميد، والرؤية، ورأي الطلاب
begin;
select plan(34);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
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
create function pg_temp.res(p_student uuid) returns public.course_results language sql security definer as $$
  select * from public.course_results where course_id = 'cc000000-0000-0000-0000-000000000001' and student_id = p_student
$$;
create function pg_temp.status() returns text language sql security definer as $$
  select results_status from public.courses where id = 'cc000000-0000-0000-0000-000000000001'
$$;
create function pg_temp.wf() returns uuid language sql security definer as $$
  select id from public.workflow_instances where entity_type = 'course_result' and entity_id = 'cc000000-0000-0000-0000-000000000001' and status = 'in_progress'
$$;
create function pg_temp.wfrow() returns public.workflow_instances language sql security definer as $$
  select * from public.workflow_instances where id = pg_temp.wf()
$$;
create function pg_temp.act(p_action text default 'approve', p_comment text default null) returns jsonb language sql as $$
  select public.act_on_approval(pg_temp.wf(), (select current_step from pg_temp.wfrow()), (select version from pg_temp.wfrow()), p_action, p_comment)
$$;
create function pg_temp.assess() returns setof public.course_assessments language sql security definer as $$
  select * from public.course_assessments where course_id = 'cc000000-0000-0000-0000-000000000001' order by position
$$;
-- رصد شبكة: درجات طالب لكل المكوّنات بالترتيب
create function pg_temp.grade(p_student uuid, p_scores numeric[]) returns jsonb language sql as $$
  select public.submit_course_grades('cc000000-0000-0000-0000-000000000001',
    (select jsonb_agg(jsonb_build_object('assessment_id', a.id, 'student_id', p_student, 'score', p_scores[a.position]))
       from pg_temp.assess() a))
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم الدورة', 'teacher.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف الدورات', 'courses.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي أمر', null, 'guardian', '+2010000021');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000006', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة التجويد', 'course');
insert into public.courses (id, circle_id, title, pass_mark) values
  ('cc000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'التجويد المستوى الأول', 60);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 30);

-- ======================= الإعداد: المكوّنات والشرائح =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.set_course_assessments('cc000000-0000-0000-0000-000000000001', '[{"title":"حضور","weight":10,"max_score":10}]')$$),
  'forbidden', 'المعلم لا يحدد المكوّنات (courses.manage)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(jsonb_array_length(public.set_course_assessments('cc000000-0000-0000-0000-000000000001',
  '[{"title":"حضور","weight":10,"max_score":10},{"title":"واجبات","weight":30,"max_score":30},{"title":"نهائي","weight":50,"max_score":60}]') -> 'assessments'), 3,
  'مشرف الدورات يحدد ثلاثة مكوّنات (مجموعها 90 مؤقتاً)');
select is(pg_temp.err($$select public.set_course_grade_bands('cc000000-0000-0000-0000-000000000001', '[{"min":60,"label":"مقبول"},{"min":60,"label":"جيد"}]')$$),
  'validation_failed|template_bands_invalid', 'شرائح مكررة مرفوضة');
select is(public.set_course_grade_bands('cc000000-0000-0000-0000-000000000001',
  '[{"min":50,"label":"مقبول"},{"min":65,"label":"جيد"},{"min":75,"label":"جيد جداً"},{"min":90,"label":"ممتاز"}]') -> 'course' -> 'grade_bands' -> 0 ->> 'label',
  'مقبول', 'D90-2: شرائح خاصة بالدورة');
reset role;

-- ======================= الرصد والحساب =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select pg_temp.grade('51000000-0000-0000-0000-000000000001', array[9, 24, 45]);
select is(pg_temp.err($$select pg_temp.grade('51000000-0000-0000-0000-000000000002', array[9, 31, 45])$$), 'validation_failed|score_above_max', 'درجة فوق العظمى مرفوضة');
select is(pg_temp.err($$select public.submit_course_grades('cc000000-0000-0000-0000-000000000001',
  jsonb_build_array(jsonb_build_object('assessment_id', (select id from pg_temp.assess() limit 1), 'student_id', '51000000-0000-0000-0000-000000000099', 'score', 5)))$$),
  'validation_failed|student_not_in_course', 'درجة لطالب غير مسجَّل مرفوضة');
select is(pg_temp.err($$select public.submit_course_results('cc000000-0000-0000-0000-000000000001')$$), 'invalid_state|weights_not_100', 'AC-4.11: مجموع الأوزان ≠ 100 يمنع الإرسال');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
-- تعديل النهائي إلى 60 من 60: الأوزان 10 + 30 + 60 = 100 (EX-3.6)
select public.set_course_assessments('cc000000-0000-0000-0000-000000000001',
  (select jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'weight', case when a.position = 3 then 60 else a.weight end, 'max_score', a.max_score) order by a.position)
     from pg_temp.assess() a));
reset role;
select is((pg_temp.res('51000000-0000-0000-0000-000000000001')).final_score, 78.00::numeric(5,2), 'AC-4.1: EX-3.6 = 78');
select is((pg_temp.res('51000000-0000-0000-0000-000000000001')).grade, 'جيد جداً', 'التقدير من شرائح الدورة (78 ≥ 75)');
select is((pg_temp.res('51000000-0000-0000-0000-000000000001')).passed, true, 'ناجح (≥ 60)');
select is((pg_temp.res('51000000-0000-0000-0000-000000000002')).final_score, null, 'من نقصت درجاته بلا مجموع');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.submit_course_results('cc000000-0000-0000-0000-000000000001')$$), 'invalid_state|grades_incomplete', 'D90-3: خانة فارغة تمنع الإرسال');
select pg_temp.grade('51000000-0000-0000-0000-000000000002', array[0, 10, 20]);
select is((pg_temp.res('51000000-0000-0000-0000-000000000002')).grade, 'راسب', 'ما دون أدنى شريحة راسب (30)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.get_course_evaluation('cc000000-0000-0000-0000-000000000001')$$), 'forbidden', 'مشرف مركز آخر لا يقرأ');
select is(pg_temp.err($$select pg_temp.grade('51000000-0000-0000-0000-000000000002', array[1, 1, 1])$$), 'forbidden', 'ولا يرصد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is(jsonb_array_length(public.my_course_results()), 0, 'الطالب لا يرى النتيجة قبل الاعتماد');
reset role;

-- ======================= الإرسال والاعتماد عبر المحرك =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.submit_course_results('cc000000-0000-0000-0000-000000000001') -> 'course' ->> 'results_status', 'in_review', 'المعلم يرسل النتائج للاعتماد');
select is(pg_temp.err($$select pg_temp.grade('51000000-0000-0000-0000-000000000002', array[1, 1, 1])$$), 'invalid_state|course_results_locked', 'AC-4.12: الرصد مجمَّد أثناء الاعتماد');
reset role;
select is(jsonb_array_length((pg_temp.wfrow()).definition_snapshot -> 'steps'), 2, 'المسار: مشرف المركز ثم مشرف الدورات أو الإدارة');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.my_pending_approvals('course_result') -> 0 -> 'entity' ->> 'kind'), 'نتائج دورة', 'في صندوق مشرف المركز');
select is(pg_temp.act() ->> 'current_step', '2', 'مشرف المركز يعتمد الخطوة 1');
reset role;
-- مشرف الدورات رصد درجة: لا يعتمد (D90-1)
insert into public.course_graders (course_id, user_id) values ('cc000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000006');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.act()$$), 'forbidden|sod_preparer', 'AC-4.13: من رصد لا يعتمد');
select is(jsonb_array_length(public.my_pending_approvals('course_result')), 0, 'ولا تظهر في صندوقه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.act() ->> 'status', 'approved', 'المدير يعتمد الخطوة 2');
reset role;
select is(pg_temp.status(), 'approved', 'النتائج معتمدة');
select is((select count(*)::int from public.notifications where kind = 'course_results_approved'), 3, 'إشعار الطالبين وولي الأمر');
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select is(jsonb_array_length(public.my_course_results()), 1, 'ولي الأمر يرى نتيجة ابنه فقط');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is(public.my_course_results() -> 0 ->> 'final_score', '78.00', 'والطالب يرى نتيجته بعد الاعتماد');

-- ======================= رأي الطالب =======================
select is(public.submit_course_feedback('cc000000-0000-0000-0000-000000000001', 5, 'مفيدة') ->> 'saved', 'true', 'الطالب يرسل رأيه');
select is(pg_temp.err($$select public.submit_course_feedback('cc000000-0000-0000-0000-000000000001', 4)$$), 'conflict|feedback_already_submitted', 'AC-4.14: مرة واحدة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.get_course_feedback('cc000000-0000-0000-0000-000000000001') -> 'items', 'null'::jsonb, 'المعلم يرى المجمَّع فقط');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(jsonb_array_length(public.get_course_feedback('cc000000-0000-0000-0000-000000000001') -> 'items'), 1, 'مشرف المركز يرى الآراء');
reset role;

-- ======================= إعادة الفتح =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(public.reopen_course_results('cc000000-0000-0000-0000-000000000001', 'تصحيح درجة') -> 'course' ->> 'results_status', 'open', 'إعادة الفتح بسبب');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is(jsonb_array_length(public.my_course_results()), 0, 'وتختفي النتيجة عن الطالب حتى إعادة الاعتماد');
reset role;

select * from finish();
rollback;
