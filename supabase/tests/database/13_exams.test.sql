-- 4B: الاختبارات: الإنشاء بلقطة قالب وقائمة مختبَرين، والحالات، والرصد بحساب الخادم (EX-3.3)، والاعتماد (SoD-5)، وإعادة الفتح، والرؤية
begin;
select plan(89);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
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
create temp table ctx (k text primary key, v text);
grant all on ctx to authenticated;
create function pg_temp.v(p text) returns text language sql as $$ select v from ctx where k = p $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف تحفيظ', 'hifz.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم 2', 'teacher.two', 'staff', null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف مركز أ', 'center.sa', 'staff', null),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف مركز ب', 'center.sb', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', null),
  ('a0000000-0000-0000-0000-000000000013', 'طالب ب', 'student.bee', 'student', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي 1', null, 'guardian', '+2010001'),
  ('a0000000-0000-0000-0000-000000000023', 'ولي ب', null, 'guardian', '+2010003');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'hifz_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 60);
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true),
  ('a0000000-0000-0000-0000-000000000023', '51000000-0000-0000-0000-000000000003', true);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-00000000000a', 'دورة أ', 'course'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c', current_date - 30);

-- قوالب: EX-3.3، وبند واحد للحدود، وقالب دورة، وقالب معطَّل
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000001', 'اختبار جزء', 'juz_test', 1,
   '{"items":[{"key":"hifz","label":"الحفظ","weight":60,"max":60},{"key":"tajweed","label":"التجويد","weight":20,"max":20},{"key":"performance","label":"الأداء","weight":20,"max":20}],"penalties":{"mistake":2,"hesitation":0.5},"pass_mark":60}',
   '[{"min":90,"label":"ممتاز"},{"min":80,"label":"جيد جداً"},{"min":70,"label":"جيد"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]'),
  ('e1000000-0000-0000-0000-000000000002', 'درجة واحدة', 'monthly', 1,
   '{"items":[{"key":"all","label":"الدرجة","weight":100,"max":100}],"pass_mark":60}',
   '[{"min":90,"label":"ممتاز"},{"min":80,"label":"جيد جداً"},{"min":70,"label":"جيد"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]'),
  ('e1000000-0000-0000-0000-000000000003', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"all","label":"الدرجة","weight":100,"max":100}],"pass_mark":60}',
   '[{"min":0,"label":"ناجح"}]');
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands, active) values
  ('e1000000-0000-0000-0000-000000000004', 'قالب قديم', 'monthly', 1,
   '{"items":[{"key":"all","label":"الدرجة","weight":100,"max":100}],"pass_mark":60}', '[{"min":0,"label":"ناجح"}]', false);

-- ======================= الإنشاء =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.create_exam('اختبار', 'juz_test', 'e1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004', p_circle => 'c1000000-0000-0000-0000-00000000000a')$$), 'forbidden', 'معلم غير الحلقة لا ينشئ اختباراً');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(pg_temp.err($$select public.create_exam('اختبار', 'juz_test', 'e1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004', p_circle => 'c1000000-0000-0000-0000-00000000000a')$$), 'forbidden', 'ومشرف مركز آخر لا ينشئ في مركز أ');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
insert into ctx select 'e1', (public.create_exam('اختبار جزء 1', 'juz_test', 'e1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  p_circle => 'c1000000-0000-0000-0000-00000000000a') ->> 'id');
select is((select count(*)::int from public.exam_candidates where exam_id = pg_temp.v('e1')::uuid), 2, 'قائمة المختبَرين = المسجَّلون في الحلقة');
select is((select template_snapshot ->> 'version' from public.exams where id = pg_temp.v('e1')::uuid), '1', 'لقطة القالب (الإصدار 1)');
select is(pg_temp.err($$select public.create_exam('اختبار', 'juz_test', 'e1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004', p_circle => 'c1000000-0000-0000-0000-00000000000d')$$),
  'invalid_state|exam_kind_circle_type_mismatch', 'اختبار جزء على حلقة دورة');
select is(pg_temp.err($$select public.create_exam('اختبار', 'juz_test', 'e1000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004', p_circle => 'c1000000-0000-0000-0000-00000000000a')$$),
  'invalid_state|template_kind_mismatch', 'قالب دورة لاختبار تحفيظ');
select is(pg_temp.err($$select public.create_exam('اختبار', 'monthly', 'e1000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000004', p_circle => 'c1000000-0000-0000-0000-00000000000a')$$),
  'invalid_state|template_inactive', 'قالب معطَّل');
select is(pg_temp.err($$select public.create_exam('اختبار', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000006', p_circle => 'c1000000-0000-0000-0000-00000000000a')$$),
  'invalid_state|examiner_not_in_center', 'مختبِر من مركز آخر');
select is(pg_temp.err($$select public.create_exam('اختبار', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', p_center => 'c0000000-0000-0000-0000-00000000000a')$$),
  'validation_failed|candidates_invalid', 'اختبار مركز بلا قائمة');
select is(pg_temp.err($$select public.create_exam('اختبار', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', p_center => 'c0000000-0000-0000-0000-00000000000a',
  p_candidates => array['51000000-0000-0000-0000-000000000003']::uuid[])$$), 'validation_failed|candidates_invalid', 'مختبَر من مركز آخر');
select is(pg_temp.err($$select public.create_exam('اختبار', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004')$$), 'validation_failed', 'يلزم حلقة أو مركز');
select is((public.create_exam('اختبار مركز', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', p_center => 'c0000000-0000-0000-0000-00000000000a',
  p_candidates => array['51000000-0000-0000-0000-000000000001']::uuid[], p_client_op_id => '99000000-0000-0000-0000-000000000001') ->> 'candidates')::int, 1, 'اختبار مركز بقائمة صريحة');
select is((public.create_exam('اختبار مركز', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', p_center => 'c0000000-0000-0000-0000-00000000000a',
  p_candidates => array['51000000-0000-0000-0000-000000000001']::uuid[], p_client_op_id => '99000000-0000-0000-0000-000000000001') ->> 'candidates'), null, 'إعادة الإرسال بنفس المعرّف ترجع الأصل');
reset role;
select is((select count(*)::int from public.exams where title = 'اختبار مركز'), 1, 'دون اختبار مكرر');

-- تعديل القالب لاحقاً لا يغيّر اللقطة (BR-3.2)
update public.evaluation_templates set active = false where id = 'e1000000-0000-0000-0000-000000000001';
insert into public.evaluation_templates (name, kind, version, criteria, grade_bands) values
  ('اختبار جزء', 'juz_test', 2, '{"items":[{"key":"x","label":"س","weight":100,"max":10}],"pass_mark":99}', '[{"min":0,"label":"ز"}]');
select is((select template_snapshot -> 'criteria' ->> 'pass_mark' from public.exams where id = pg_temp.v('e1')::uuid), '60', 'تعديل القالب لا يؤثر على اختبار قائم');

-- ======================= الحالات =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'scoring', 1)$$, pg_temp.v('e1'))), 'invalid_state|invalid_transition', 'لا انتقال من المسودة إلى الرصد');
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'scheduled', 1)$$, pg_temp.v('e1'))), 'validation_failed|scheduled_at_required', 'الجدولة تتطلب موعداً');
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'scheduled', 7, now())$$, pg_temp.v('e1'))), 'stale_version', 'نسخة قديمة');
select is((public.set_exam_status(pg_temp.v('e1')::uuid, 'scheduled', 1, now() + interval '1 day') ->> 'status'), 'scheduled', 'مسودة ← مجدول');
select is(pg_temp.err(format($$select public.set_exam_candidates(%L, array['51000000-0000-0000-0000-000000000003']::uuid[], 2)$$, pg_temp.v('e1'))), 'validation_failed|candidates_invalid', 'تعديل القائمة بطالب من مركز آخر');
select is((public.set_exam_candidates(pg_temp.v('e1')::uuid, array['51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002']::uuid[], 2) ->> 'candidates')::int, 2, 'تعديل القائمة قبل الرصد');
select is((public.set_exam_status(pg_temp.v('e1')::uuid, 'scoring', 3) ->> 'status'), 'scoring', 'مجدول ← رصد');
select is(pg_temp.err(format($$select public.set_exam_candidates(%L, array['51000000-0000-0000-0000-000000000001']::uuid[], 4)$$, pg_temp.v('e1'))), 'invalid_state|candidates_locked', 'القائمة مقفلة بعد بدء الرصد');
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'scored', 4)$$, pg_temp.v('e1'))), 'invalid_state|results_incomplete', 'لا «مرصود» قبل اكتمال النتائج');
reset role;

-- ======================= الرصد (EX-3.3) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.submit_exam_scores(pg_temp.v('e1')::uuid, jsonb_build_array(jsonb_build_object(
  'student_id', '51000000-0000-0000-0000-000000000001', 'scores', '{"hifz":55,"tajweed":18,"performance":17}'::jsonb, 'mistakes', 3, 'hesitations', 4,
  'total', 100, 'grade', 'ممتاز', 'passed', true))) -> 0 ->> 'total')::numeric, 82.00, 'EX-3.3: المجموع 82 (وtotal المرسل من العميل يُتجاهل)');
select is((select grade from public.exam_results where student_id = '51000000-0000-0000-0000-000000000001' and exam_id = pg_temp.v('e1')::uuid), 'جيد جداً', 'التقدير: جيد جداً');
select is((select passed from public.exam_results where student_id = '51000000-0000-0000-0000-000000000001' and exam_id = pg_temp.v('e1')::uuid), true, 'ناجح');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":55,"tajweed":18,"performance":17,"bonus":5}}]'::jsonb)$$, pg_temp.v('e1'))),
  'validation_failed|scores_invalid', 'بند غير موجود في القالب');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":55,"tajweed":18}}]'::jsonb)$$, pg_temp.v('e1'))),
  'validation_failed|scores_invalid', 'بند ناقص');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":61,"tajweed":18,"performance":17}}]'::jsonb)$$, pg_temp.v('e1'))),
  'validation_failed|score_out_of_range', 'درجة فوق القصوى');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":-1,"tajweed":18,"performance":17}}]'::jsonb)$$, pg_temp.v('e1'))),
  'validation_failed|score_out_of_range', 'درجة سالبة');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":"55","tajweed":18,"performance":17}}]'::jsonb)$$, pg_temp.v('e1'))),
  'validation_failed|scores_invalid', 'درجة نصية');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000003","scores":{"hifz":55,"tajweed":18,"performance":17}}]'::jsonb)$$, pg_temp.v('e1'))),
  'invalid_state|student_not_candidate', 'طالب خارج القائمة');
-- القص عند الصفر
select is((public.submit_exam_scores(pg_temp.v('e1')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":0,"tajweed":0,"performance":0},"mistakes":50}]'::jsonb) -> 0 ->> 'total')::numeric, 0.00, 'القص عند الصفر');
select is((select grade from public.exam_results where student_id = '51000000-0000-0000-0000-000000000002' and exam_id = pg_temp.v('e1')::uuid), 'راسب', 'تقدير الصفر');
-- إعادة الإرسال idempotent وإصدار النسخة
select is((public.submit_exam_scores(pg_temp.v('e1')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":50,"tajweed":10,"performance":10},"client_op_id":"99000000-0000-0000-0000-000000000011","base_version":1}]'::jsonb) -> 0 ->> 'version')::int, 2, 'تعديل نتيجة قائمة يرفع النسخة');
select is((public.submit_exam_scores(pg_temp.v('e1')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":50,"tajweed":10,"performance":10},"client_op_id":"99000000-0000-0000-0000-000000000011","base_version":1}]'::jsonb) -> 0 ->> 'version')::int, 2, 'إعادة الإرسال بنفس المعرّف لا تعيد التنفيذ');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":50,"tajweed":10,"performance":10},"base_version":1}]'::jsonb)$$, pg_temp.v('e1'))), 'stale_version', 'base_version قديم');
select is(pg_temp.err($$insert into public.exam_results (exam_id, student_id, center_id, scores, total, grade, passed, entered_by)
  values (gen_random_uuid(), '51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '{}', 100, 'ممتاز', true, 'a0000000-0000-0000-0000-000000000003')$$),
  'permission denied for table exam_results', 'لا كتابة مباشرة على النتائج');
reset role;

-- من لا يرصد
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"hifz":1,"tajweed":1,"performance":1}}]'::jsonb)$$, pg_temp.v('e1'))), 'forbidden', 'مشرف مركز آخر لا يرصد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"hifz":60,"tajweed":20,"performance":20}}]'::jsonb)$$, pg_temp.v('e1'))), 'forbidden', 'الطالب لا يرصد لنفسه');
reset role;
-- المختبِر الذي اختاره المشرف يرصد
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.submit_exam_scores(pg_temp.v('e1')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000002","scores":{"hifz":60,"tajweed":20,"performance":20}}]'::jsonb) -> 0 ->> 'total')::numeric, 100.00, 'المختبِر المعيَّن يرصد (100)');
select is((public.get_exam_scoring_sheet(pg_temp.v('e1')::uuid) -> 'rows' -> 0 -> 'result' ->> 'total') is not null, true, 'ورقة الرصد للمختبِر');
reset role;

-- الحدود: بند واحد
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
insert into ctx select 'e2', (public.create_exam('حدود', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', p_circle => 'c1000000-0000-0000-0000-00000000000a') ->> 'id');
select public.set_exam_status(pg_temp.v('e2')::uuid, 'scheduled', 1, now());
select public.set_exam_status(pg_temp.v('e2')::uuid, 'scoring', 2);
select is((public.submit_exam_scores(pg_temp.v('e2')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"all":90}}]'::jsonb) -> 0 ->> 'grade'), 'ممتاز', 'الحد 90 = ممتاز');
select is((public.submit_exam_scores(pg_temp.v('e2')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"all":89.99}}]'::jsonb) -> 0 ->> 'grade'), 'جيد جداً', '89.99 = جيد جداً');
select is((public.submit_exam_scores(pg_temp.v('e2')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"all":60}}]'::jsonb) -> 0 ->> 'passed')::boolean, true, 'عند درجة النجاح تماماً: ناجح');
select is((public.submit_exam_scores(pg_temp.v('e2')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"all":59.99}}]'::jsonb) -> 0 ->> 'passed')::boolean, false, 'دونها: راسب');
select is((public.submit_exam_scores(pg_temp.v('e2')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"all":33.335}}]'::jsonb) -> 0 ->> 'total')::numeric, 33.34, 'التقريب لمنزلتين: نصف للأعلى');
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'scored', 3)$$, pg_temp.v('e2'))), 'invalid_state|results_incomplete', 'نتيجة واحدة من اثنتين: غير مكتمل');
reset role;

-- ======================= الاعتماد وSoD-5 =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is((public.set_exam_status(pg_temp.v('e1')::uuid, 'scored', 4) ->> 'status'), 'scored', 'اكتمال النتائج ← مرصود');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"hifz":60,"tajweed":20,"performance":20}}]'::jsonb)$$, pg_temp.v('e1'))),
  'invalid_state|exam_not_scoring', 'لا رصد بعد «مرصود»');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err(format($$select public.approve_exam(%L, 5)$$, pg_temp.v('e1'))), 'forbidden', 'والمعلم لا يعتمد');
reset role;

-- اختبار آخر: المشرف العام للتحفيظ هو المختبِر ويرصد، ثم لا يعتمد (SoD-5)
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
insert into ctx select 'e3', (public.create_exam('SoD', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000002', p_center => 'c0000000-0000-0000-0000-00000000000a',
  p_candidates => array['51000000-0000-0000-0000-000000000001']::uuid[]) ->> 'id');
select public.set_exam_status(pg_temp.v('e3')::uuid, 'scheduled', 1, now());
select public.set_exam_status(pg_temp.v('e3')::uuid, 'scoring', 2);
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.submit_exam_scores(pg_temp.v('e3')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"all":80}}]'::jsonb);
select public.set_exam_status(pg_temp.v('e3')::uuid, 'scored', 3);
-- D288: مع وجود مدير القسم الاعتماد خطوتان
select public.approve_exam(pg_temp.v('e3')::uuid, 4);
select is((public.approve_exam(pg_temp.v('e3')::uuid, 5) ->> 'status'), 'approved', 'D93: من رصد يعتمد إن ملك الصلاحية');
reset role;

-- D93: المعلم ينشئ فيبقى بانتظار المشرف، والمشرف يعتمد
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into ctx select 'e9', (public.create_exam('معلم', 'juz_test', (select id from public.evaluation_templates where kind = 'juz_test' and active), 'a0000000-0000-0000-0000-000000000003',
  p_circle => (select circle_id from public.circle_teachers where user_id = 'a0000000-0000-0000-0000-000000000003' limit 1)) ->> 'id');
select is((select status from public.exams where id = pg_temp.v('e9')::uuid), 'pending_approval', 'D93: اختبار المعلم بانتظار المشرف');
select is(pg_temp.err(format($$select public.review_exam(%L, true, 1)$$, pg_temp.v('e9'))), 'forbidden', 'D93: المعلم لا يعتمد اختباره');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is((public.review_exam(pg_temp.v('e9')::uuid, true, 1) ->> 'status'), 'draft', 'D93: المشرف يعتمد الاختبار');
reset role;

-- اختبار e1: المشرف العام للتحفيظ لم يرصد فيه فيعتمد
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.approve_exam(pg_temp.v('e1')::uuid, 5);
select is((public.approve_exam(pg_temp.v('e1')::uuid, 6) ->> 'status'), 'approved', 'اعتماد e1 بمن لم يرصد');
select is(pg_temp.err(format($$select public.approve_exam(%L, 7)$$, pg_temp.v('e1'))), 'invalid_state|exam_not_scored', 'لا اعتماد مرتين');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"hifz":60,"tajweed":20,"performance":20}}]'::jsonb)$$, pg_temp.v('e1'))),
  'invalid_state|exam_not_scoring', 'AC-4.4: الرصد مرفوض بعد الاعتماد');
reset role;
select is((select approved_by from public.exams where id = pg_temp.v('e1')::uuid), 'a0000000-0000-0000-0000-000000000002'::uuid, 'يُسجَّل المعتمِد');

-- ======================= الرؤية (E4، AC-4.5) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is((select count(*)::int from public.exams where id = pg_temp.v('e1')::uuid), 1, 'الطالب يرى اختباره بعد الاعتماد');
select is((select count(*)::int from public.exam_results where exam_id = pg_temp.v('e1')::uuid), 1, 'ونتيجته هو فقط');
select is((select total from public.exam_results where exam_id = pg_temp.v('e1')::uuid), 82.00, 'نتيجته 82');
select is((select count(*)::int from public.exam_reopen_log), 0, 'ولا يرى سجل إعادة الفتح');
select is(pg_temp.err(format($$select public.get_exam_scoring_sheet(%L)$$, pg_temp.v('e1'))), 'not_found', 'ولا ورقة الرصد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000012');
set local role authenticated;
select is((select count(*)::int from public.exam_results where student_id = '51000000-0000-0000-0000-000000000001'), 0, 'طالب آخر لا يرى نتيجة زميله');
select is((select count(*)::int from public.exam_results where exam_id = pg_temp.v('e1')::uuid), 1, 'ويرى نتيجته');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select is((select count(distinct student_id)::int from public.exam_results), 1, 'ولي الأمر يرى نتائج ابنه فقط');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000023');
set local role authenticated;
select is((select count(*)::int from public.exams), 0, 'ولي أمر طالب لم يُختبر: لا شيء');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is((select count(*)::int from public.exams), 0, 'مشرف مركز ب لا يرى اختبارات مركز أ');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select ok((select count(*) from public.exams where id = pg_temp.v('e1')::uuid) = 1, 'معلم الحلقة يرى');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select results_eq(
  $$select id from public.exams where id in (pg_temp.v('e1')::uuid, pg_temp.v('e2')::uuid)$$,
  $$select pg_temp.v('e2')::uuid$$,
  'المختبِر من خارج الحلقة يرى الاختبار المعيَّن له فقط');
reset role;

-- ======================= إعادة الفتح =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err(format($$select public.reopen_exam(%L, 'سبب كافٍ', 7)$$, pg_temp.v('e1'))), 'forbidden', 'مشرف المركز لا يعيد الفتح');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err(format($$select public.reopen_exam(%L, 'ab', 7)$$, pg_temp.v('e1'))), 'validation_failed', 'السبب إلزامي');
select is(pg_temp.err(format($$select public.reopen_exam(%L, 'سبب كافٍ', 3)$$, pg_temp.v('e2'))), 'invalid_state|exam_not_approved', 'لا إعادة فتح لاختبار غير معتمد');
select is((public.reopen_exam(pg_temp.v('e1')::uuid, 'خطأ في رصد درجة', 7) ->> 'status'), 'reopened', 'إعادة الفتح');
select is((select count(*)::int from public.exam_reopen_log where exam_id = pg_temp.v('e1')::uuid), 1, 'تُسجَّل في السجل');
select is(pg_temp.err(format($$select public.submit_exam_scores(%L, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"hifz":60,"tajweed":20,"performance":20}}]'::jsonb)$$, pg_temp.v('e1'))),
  'invalid_state|exam_not_scoring', 'لا رصد في «أُعيد فتحه» قبل العودة إلى الرصد');
reset role;
select is((select approved_by from public.exams where id = pg_temp.v('e1')::uuid), null, 'يُمسح المعتمِد');
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is((select count(*)::int from public.exam_results where exam_id = pg_temp.v('e1')::uuid), 0, 'AC-4.8: النتيجة تختفي عن الطالب عند إعادة الفتح');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select is((select count(*)::int from public.exams where id = pg_temp.v('e1')::uuid), 0, 'وعن ولي الأمر');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is((select count(*)::int from public.exam_reopen_log), 1, 'والطاقم يرى سجل إعادة الفتح');
select is((public.set_exam_status(pg_temp.v('e1')::uuid, 'scoring', 8) ->> 'status'), 'scoring', 'العودة إلى الرصد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.submit_exam_scores(pg_temp.v('e1')::uuid, '[{"student_id":"51000000-0000-0000-0000-000000000001","scores":{"hifz":60,"tajweed":20,"performance":20}}]'::jsonb) -> 0 ->> 'total')::numeric, 100.00, 'تصحيح النتيجة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select public.set_exam_status(pg_temp.v('e1')::uuid, 'scored', 9);
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.approve_exam(pg_temp.v('e1')::uuid, 10);
select is((public.approve_exam(pg_temp.v('e1')::uuid, 11) ->> 'status'), 'approved', 'إعادة الاعتماد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is((select total from public.exam_results where exam_id = pg_temp.v('e1')::uuid), 100.00, 'تعود النتيجة المصحَّحة للطالب');
reset role;

-- ======================= الإلغاء =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
insert into ctx select 'e4', (public.create_exam('للإلغاء', 'monthly', 'e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', p_circle => 'c1000000-0000-0000-0000-00000000000a') ->> 'id');
select is((public.set_exam_status(pg_temp.v('e4')::uuid, 'cancelled', 1) ->> 'status'), 'cancelled', 'مسودة ← ملغى');
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'scoring', 2)$$, pg_temp.v('e4'))), 'invalid_state|invalid_transition', 'الملغى نهائي');
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'cancelled', 3)$$, pg_temp.v('e2'))), 'invalid_state|invalid_transition', 'لا إلغاء بعد الرصد');

select * from finish();
rollback;
