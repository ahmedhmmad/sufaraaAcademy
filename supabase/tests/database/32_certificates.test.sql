-- المرحلة 8 (spec/24، D91): الشهادات: المنحة، وSoD-6، والأهلية، وعدم التكرار، والتوقيع بالترتيب، والإصدار، والإلغاء، والتحقق، وسرية التوقيع
begin;
select plan(32);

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
create function pg_temp.cert(p_student uuid) returns public.certificates language sql security definer as $$
  select * from public.certificates where student_id = p_student order by created_at desc limit 1
$$;
create function pg_temp.wf(p_cert uuid) returns public.workflow_instances language sql security definer as $$
  select * from public.workflow_instances where entity_type = 'certificate' and entity_id = p_cert
$$;
create function pg_temp.sign(p_cert uuid) returns jsonb language sql as $$
  select public.act_on_approval((pg_temp.wf(p_cert)).id, (pg_temp.wf(p_cert)).current_step, (pg_temp.wf(p_cert)).version, 'approve', null)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف الدورات', 'courses.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000008', 'مشرف عام', 'gen.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي أمر', null, 'guardian', '+2010000021');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000006', 'courses_supervisor'),
  ('a0000000-0000-0000-0000-000000000008', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true);
-- منحة فردية لولي الأمر (ليثبت SoD-6 لا غياب المنحة)
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000021', 'courses_supervisor');
insert into public.circles (id, center_id, name, type) values ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة', 'course');
insert into public.courses (id, circle_id, title, results_status) values
  ('cc000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'التجويد', 'approved');
insert into public.course_results (course_id, student_id, final_score, grade, passed) values
  ('cc000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 88, 'جيد جداً', true),
  ('cc000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002', 40, 'راسب', false);

-- ======================= الموقّعون والقوالب =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.save_signatory('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية')$$), 'forbidden', 'مشرف المركز لا يدير الموقّعين');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
create temp table sg on commit drop as select (public.save_signatory('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية') ->> 'id')::uuid as id;
select is((public.certificate_admin_data() -> 'signatories' -> 0 ->> 'has_signature')::boolean, false, 'موقّع بلا صورة بعد');
create temp table tp on commit drop as select (public.save_certificate_template(null, 'إتمام دورة', 'course_completion', 'شهادة إتمام دورة',
  'تشهد الأكاديمية بأن {student} أتم {course} بتقدير {grade}', array[(select id from sg)]) ->> 'id')::uuid as id;
create temp table th on commit drop as select (public.save_certificate_template(null, 'تكريم', 'honor', 'شهادة تكريم', 'تكرّم الأكاديمية {student} {reason}', '{}') ->> 'id')::uuid as id;
grant select on sg, tp, th to public;
reset role;
-- صورة التوقيع: service_role يضبطها، ولا يقرؤها أي حساب (AC-8.6)
set local role service_role;
select public.admin_set_signature_key((select id from sg), '11111111-1111-1111-1111-111111111111.png');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select signature_key from public.signatories$$), 'permission denied for table signatories', 'AC-8.6: الجدول لا يُقرأ حتى للمدير');
select is((public.certificate_admin_data() -> 'signatories' -> 0) ? 'signature_key', false, 'ولا تحمل بيانات الإدارة مفتاح الصورة');
select is(pg_temp.err($$select public.admin_certificate_render_data((select id from tp))$$), 'permission denied for function admin_certificate_render_data', 'وبيانات الرسم لـ service_role وحده');
reset role;

-- ======================= الطلب (BR-6.2) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.request_certificate((select id from tp), '51000000-0000-0000-0000-000000000001', 'cc000000-0000-0000-0000-000000000001')$$),
  'forbidden', 'AC-8.1: بلا منحة (مشرف المركز منحته فردية فقط) مرفوض');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select is(pg_temp.err($$select public.request_certificate((select id from tp), '51000000-0000-0000-0000-000000000001', 'cc000000-0000-0000-0000-000000000001')$$),
  'forbidden|sod_family', 'AC-8.2: ولي أمر لديه المنحة لا يصدر لابنه (SoD-6)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.request_certificate((select id from tp), '51000000-0000-0000-0000-000000000001', 'cc000000-0000-0000-0000-000000000001')$$),
  'forbidden|requester_is_signatory', 'AC-8.8: الموقّع لا يطلب شهادة يوقّعها');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(pg_temp.err($$select public.request_certificate((select id from tp), '51000000-0000-0000-0000-000000000002', 'cc000000-0000-0000-0000-000000000001')$$),
  'invalid_state|not_eligible', 'AC-8.7: الراسب غير مؤهَّل');
select is(jsonb_array_length(public.certificate_candidates((select id from tp))), 1, 'المؤهَّلون: الناجح وحده');
select is(public.request_certificate((select id from tp), '51000000-0000-0000-0000-000000000001', 'cc000000-0000-0000-0000-000000000001') ->> 'status',
  'pending_signatures', 'مشرف الدورات يطلب: بانتظار التوقيع');
select matches((pg_temp.cert('51000000-0000-0000-0000-000000000001')).serial, '^SQA-\d{4}-\d{6}$', 'BR-6.7: الرقم');
select matches((pg_temp.cert('51000000-0000-0000-0000-000000000001')).verify_code, '^[A-Z2-7]{26}$', 'BR-6.4: رمز التحقق 26 حرفاً base32');
select is(pg_temp.err($$select public.request_certificate((select id from tp), '51000000-0000-0000-0000-000000000001', 'cc000000-0000-0000-0000-000000000001')$$),
  'duplicate|certificate_exists', 'AC-8.3: طلب ثان للطالب والقالب والكيان نفسه');
select is(jsonb_array_length(public.certificate_candidates((select id from tp))), 0, 'ولا يظهر في المؤهَّلين بعد طلبه');
select is(pg_temp.err($$select public.request_certificate((select id from th), '51000000-0000-0000-0000-000000000002', null, '')$$),
  'forbidden', 'التكريم يحتاج منحة grant:honor');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is(pg_temp.err($$select public.request_certificate((select id from th), '51000000-0000-0000-0000-000000000002', null, '')$$),
  'validation_failed|justification_required', 'AC-8.7: التكريم بلا تبرير مرفوض');
select is(public.request_certificate((select id from th), '51000000-0000-0000-0000-000000000002', null, 'لتميزه في المسابقة') ->> 'status', 'rendering',
  'قالب بلا موقّعين: جاهز للرسم مباشرة');
reset role;

-- ======================= التوقيع بالترتيب (AC-8.8) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.sign((pg_temp.cert('51000000-0000-0000-0000-000000000001')).id)$$), 'forbidden', 'غير الموقّع لا يوقّع (ولا تصعيد)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.my_pending_approvals('certificate') -> 0 -> 'entity' ->> 'kind'), 'شهادة', 'في صندوق الموقّع');
select is(pg_temp.sign((pg_temp.cert('51000000-0000-0000-0000-000000000001')).id) ->> 'status', 'approved', 'الموقّع يوقّع');
reset role;
select is((pg_temp.cert('51000000-0000-0000-0000-000000000001')).status, 'rendering', 'بعد آخر توقيع: بانتظار الرسم على الخادم');

-- ======================= الإصدار (service_role بعد الرسم والختم) =======================
set local role service_role;
select is(public.admin_certificate_render_data((pg_temp.cert('51000000-0000-0000-0000-000000000001')).id) -> 'signatures' -> 0 ->> 'signature_key',
  '11111111-1111-1111-1111-111111111111.png', 'مولّد PDF يقرأ مفتاح صورة التوقيع');
select public.admin_finalize_certificate((pg_temp.cert('51000000-0000-0000-0000-000000000001')).id, '22222222-2222-2222-2222-222222222222.pdf',
  repeat('a', 64), 'c2VhbA', 'k1', now());
select is(public.admin_verify_certificate((pg_temp.cert('51000000-0000-0000-0000-000000000001')).verify_code) ->> 'status', 'issued', 'التحقق: صحيحة');
reset role;
select is((select count(*)::int from public.notifications where kind = 'certificate_issued'), 2, 'إشعار الطالب وولي الأمر');
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select is((select count(*)::int from jsonb_array_elements(public.list_certificates()) x where x ->> 'student' = 'طالب أول' and x ->> 'status' = 'issued'), 1,
  'ولي الأمر يرى شهادة ابنه الصادرة');
reset role;

-- ======================= الإلغاء والخصوصية (BR-6.5، 6.6) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(pg_temp.err($$select public.revoke_certificate((pg_temp.cert('51000000-0000-0000-0000-000000000001')).id, 'خطأ')$$), 'forbidden', 'مشرف الدورات لا يلغي');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select public.set_certificate_name_hidden((pg_temp.cert('51000000-0000-0000-0000-000000000001')).id, true);
select is(public.revoke_certificate((pg_temp.cert('51000000-0000-0000-0000-000000000001')).id, 'خطأ في الاسم') ->> 'status', 'revoked', 'الإلغاء بسبب');
reset role;
set local role service_role;
select is(public.admin_verify_certificate((pg_temp.cert('51000000-0000-0000-0000-000000000001')).verify_code) ->> 'revoke_reason', 'خطأ في الاسم', 'AC-8.4: التحقق يُظهر الإلغاء وسببه');
select is(public.admin_verify_certificate((pg_temp.cert('51000000-0000-0000-0000-000000000001')).verify_code) ->> 'student', null, 'BR-6.6: الاسم مخفي عند الطلب');
reset role;

-- ======================= D92: اختبار «نهائي دورة» معتمد وناجح يكفي للأهلية =======================
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000009', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":60}',
   '[{"min":90,"label":"ممتاز"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]');
insert into public.exams (id, title, kind, template_id, template_snapshot, circle_id, center_id, course_id, examiner_id, status, approved_by, approved_at) values
  ('ee000000-0000-0000-0000-000000000001', 'نهائي التجويد', 'course_final', 'e1000000-0000-0000-0000-000000000009', '{}',
   'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'cc000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000002', 'approved', 'a0000000-0000-0000-0000-000000000001', now());
insert into public.exam_results (exam_id, student_id, center_id, scores, total, grade, passed, entered_by) values
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '{}', 75, 'مقبول', true,
   'a0000000-0000-0000-0000-000000000002');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is((select count(*)::int from jsonb_array_elements(public.certificate_candidates((select id from tp))) c where c ->> 'student' = 'طالب ثان'), 1,
  'D92: الراسب في نتائج الدورة الناجح في نهائيها المعتمد يظهر في المؤهَّلين');
select is(public.request_certificate((select id from tp), '51000000-0000-0000-0000-000000000002', 'cc000000-0000-0000-0000-000000000001') ->> 'status',
  'pending_signatures', 'ويُطلب له شهادة إتمام الدورة');
reset role;

select * from finish();
rollback;
