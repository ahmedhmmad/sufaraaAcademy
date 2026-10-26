-- 4A: قوالب التقييم: التحقق من البنية، والإصدارات الثابتة، والصلاحيات (حفظ/دورات)، والرؤية للطاقم فقط
begin;
select plan(29);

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

insert into public.centers (id, name, code, country_code, currency) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف تحفيظ', 'hifz.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف دورات', 'course.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم', 'teacher.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف مركز', 'center.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.one', 'student', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي', null, 'guardian', '+2010001');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true);

-- قالب صالح (EX-3.3) وتقديراته
create function pg_temp.good() returns jsonb language sql as $$
  select '{"items":[{"key":"hifz","label":"الحفظ","weight":60,"max":60},{"key":"tajweed","label":"التجويد","weight":20,"max":20},{"key":"performance","label":"الأداء","weight":20,"max":20}],"penalties":{"mistake":2,"hesitation":0.5},"pass_mark":60}'::jsonb
$$;
create function pg_temp.bands() returns jsonb language sql as $$
  select '[{"min":90,"label":"ممتاز"},{"min":80,"label":"جيد جداً"},{"min":70,"label":"جيد"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]'::jsonb
$$;

-- ======================= الصلاحيات =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_evaluation_template('قالب', 'juz_test', pg_temp.good(), pg_temp.bands())$$), 'forbidden', 'المعلم لا ينشئ قوالب');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_evaluation_template('قالب', 'juz_test', pg_temp.good(), pg_temp.bands())$$), 'forbidden', 'ولا مشرف المركز (القوالب للإدارة العامة)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_evaluation_template('قالب تحفيظ', 'juz_test', pg_temp.good(), pg_temp.bands())$$), 'forbidden', 'مشرف الدورات لا ينشئ قالب تحفيظ (h)');
select is((public.upsert_evaluation_template('قالب دورة', 'course_final', pg_temp.good(), pg_temp.bands()) ->> 'version')::int, 1, 'مشرف الدورات ينشئ قالب دورة (c)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_evaluation_template('قالب دورة آخر', 'course_test', pg_temp.good(), pg_temp.bands())$$), 'forbidden', 'ومشرف التحفيظ لا ينشئ قالب دورة');
select is((public.upsert_evaluation_template('اختبار جزء', 'juz_test', pg_temp.good(), pg_temp.bands()) ->> 'version')::int, 1, 'مشرف التحفيظ ينشئ قالب تحفيظ');
reset role;

-- ======================= التحقق من البنية (المدير) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_evaluation_template('س', 'juz_test', pg_temp.good(), pg_temp.bands())$$), 'validation_failed', 'اسم قصير');
select is(pg_temp.err($$select public.upsert_evaluation_template('قالب', 'unknown_kind', pg_temp.good(), pg_temp.bands())$$), 'validation_failed', 'نوع غير معروف');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('بأوزان خطأ', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"a","label":"أ","weight":50,"max":10},{"key":"b","label":"ب","weight":40,"max":10}],"pass_mark":60}')),
  'validation_failed|template_weights_must_sum_100', 'مجموع الأوزان ≠ 100');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('مفتاح مكرر', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"a","label":"أ","weight":50,"max":10},{"key":"a","label":"ب","weight":50,"max":10}],"pass_mark":60}')),
  'validation_failed|template_duplicate_key', 'مفتاح بند مكرر');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('درجة قصوى', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"a","label":"أ","weight":100,"max":0}],"pass_mark":60}')),
  'validation_failed|template_item_invalid', 'درجة قصوى صفر');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('مفتاح عربي', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"الحفظ","label":"أ","weight":100,"max":10}],"pass_mark":60}')),
  'validation_failed|template_item_invalid', 'مفتاح غير لاتيني');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('خصم سالب', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"a","label":"أ","weight":100,"max":10}],"penalties":{"mistake":-1},"pass_mark":60}')),
  'validation_failed|template_penalties_invalid', 'خصم سالب');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('خصم مجهول', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"a","label":"أ","weight":100,"max":10}],"penalties":{"cheating":5},"pass_mark":60}')),
  'validation_failed|template_penalties_invalid', 'نوع خصم غير معروف');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('نجاح خطأ', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"a","label":"أ","weight":100,"max":10}],"pass_mark":150}')),
  'validation_failed|template_pass_mark_invalid', 'درجة نجاح خارج المدى');
select is(pg_temp.err(format($f$select public.upsert_evaluation_template('حقل زائد', 'monthly', %L::jsonb, pg_temp.bands())$f$,
  '{"items":[{"key":"a","label":"أ","weight":100,"max":10}],"pass_mark":60,"extra":1}')),
  'validation_failed|template_unknown_field', 'حقل غير معروف في القالب');
select is(pg_temp.err($$select public.upsert_evaluation_template('تقديرات', 'monthly', pg_temp.good(), '[{"min":50,"label":"مقبول"}]'::jsonb)$$),
  'validation_failed|template_bands_must_start_at_zero', 'التقديرات لا تبدأ من 0');
select is(pg_temp.err($$select public.upsert_evaluation_template('تقديرات', 'monthly', pg_temp.good(), '[{"min":0,"label":"أ"},{"min":0,"label":"ب"}]'::jsonb)$$),
  'validation_failed|template_bands_invalid', 'حد أدنى مكرر في التقديرات');

-- ======================= الإصدارات =======================
select is((public.upsert_evaluation_template('اختبار جزء', 'juz_test', pg_temp.good(), pg_temp.bands()) ->> 'version')::int, 2, 'الاسم نفسه: إصدار جديد');
select is((select count(*)::int from public.evaluation_templates where name = 'اختبار جزء' and active), 1, 'إصدار نشط واحد فقط');
select is((select version from public.evaluation_templates where name = 'اختبار جزء' and active), 2, 'والنشط هو الأحدث');
select is(pg_temp.err($$select public.upsert_evaluation_template('اختبار جزء', 'monthly', pg_temp.good(), pg_temp.bands())$$), 'invalid_state|template_kind_is_immutable', 'نوع الاسم ثابت');
select is((public.upsert_evaluation_template('اختبار شهري', 'monthly', pg_temp.good(), pg_temp.bands(), '99000000-0000-0000-0000-000000000001') ->> 'id') =
          (public.upsert_evaluation_template('اختبار شهري', 'monthly', pg_temp.good(), pg_temp.bands(), '99000000-0000-0000-0000-000000000001') ->> 'id'), true, 'إعادة الإرسال بنفس المعرّف لا تنشئ إصداراً ثانياً');
select is(pg_temp.err($$update public.evaluation_templates set criteria = '{}'::jsonb where name = 'اختبار شهري'$$), 'permission denied for table evaluation_templates', 'لا كتابة مباشرة من العميل');
reset role;
select is((select count(*)::int from public.evaluation_templates where name = 'اختبار شهري'), 1, 'سجل واحد');
select is(pg_temp.err($$update public.evaluation_templates set criteria = criteria || '{"pass_mark": 10}'::jsonb where name = 'اختبار شهري'$$), 'invalid_state|template_version_is_immutable', 'وحتى بامتياز الخادم: الإصدار ثابت');

-- ======================= الرؤية =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select ok((select count(*) from public.evaluation_templates) > 0, 'المعلم (طاقم) يقرأ القوالب');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is((select count(*)::int from public.evaluation_templates), 0, 'الطالب لا يرى القوالب');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select is((select count(*)::int from public.evaluation_templates), 0, 'ولا ولي الأمر');

select * from finish();
rollback;
