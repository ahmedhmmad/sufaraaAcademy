-- D147 (spec/60): المعلم يضيف طلاب حلقاته ويعدّلهم، والخطة الشهرية المستقلة، والتنبيه، والترتيب في الحلقة.
begin;
select plan(24);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب غريب', 'student.three', 'student'),
  ('a0000000-0000-0000-0000-000000000014', 'طالب جديد', 'student.four', 'student');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a', current_date);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة المعلم', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة غيره', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', current_date - 400);
alter table public.student_work disable trigger user;
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, start_idx, end_idx) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', date_trunc('month', current_date)::date, 'new_memorization', 8, null, null),
  -- D148: الطالب يصير «قراءة عربية» أدناه، فخطته تُقاس بالقراءة
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', date_trunc('month', current_date)::date, 'reading', 8, 1, 2);
alter table public.student_work enable trigger user;
-- خطة الشهر الماضي للطالب الثاني (400 ربع)، ولا خطة له هذا الشهر
insert into public.student_month_plans (student_id, month, quarters) values
  ('51000000-0000-0000-0000-000000000002', (date_trunc('month', current_date) - interval '1 month')::date, 400);

-- ── منطق التنبيه ──
select is(private.plan_alert(80, 80, 5, 30), 'increase', 'بلوغ الخطة: زيادة فوراً ولو قبل ثلث الشهر');
select is(private.plan_alert(80, 10, 5, 30), null, 'قبل ثلث الشهر: لا تنبيه بالوتيرة');
select is(private.plan_alert(80, 40, 10, 30), 'increase', 'وتيرة متوقعة أعلى من الخطة: زيادة');
select is(private.plan_alert(80, 20, 15, 30), 'decrease', 'وتيرة متوقعة أقل من الخطة: تخفيف');
select is(private.plan_alert(80, 40, 15, 30), null, 'وتيرة مطابقة للخطة: لا شيء');
select is(private.plan_alert(null, 40, 15, 30), null, 'بلا خطة: لا شيء');

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');

-- ── حفظ المعلم لطالب حلقته ──
select lives_ok($$ select public.teacher_save_student('51000000-0000-0000-0000-000000000001', 'طالب أول معدَّل', 'm', 'arabic_reading', null, '+201000001234', '+201000005678', 4) $$,
  'المعلم يعدّل طالب حلقته');
select throws_ok($$ select public.teacher_save_student('51000000-0000-0000-0000-000000000003', 'طالب غريب', 'm', null, null, null, null, 4) $$,
  'P0001', 'forbidden', 'ولا يعدّل طالب حلقة غيره');
create temp table d as select public.get_student_details('51000000-0000-0000-0000-000000000001') j;
select is((select j ->> 'full_name' from d), 'طالب أول معدَّل', 'الاسم عُدِّل');
select is((select j ->> 'whatsapp' from d), null, 'رقم الطالب لا يُقرأ كاملاً بلا صلاحية البيانات الشخصية');
select is((select j ->> 'guardian_phone_last4' from d), '5678', 'ورقم ولي الأمر محفوظ ويظهر مقنَّعاً');
select lives_ok($$ select public.teacher_save_student('51000000-0000-0000-0000-000000000001', 'طالب أول معدَّل', 'm', null, null, '', '', null) $$,
  'الحقل الفارغ لا يمسح الرقم');
select is((select (public.get_student_details('51000000-0000-0000-0000-000000000001') ->> 'whatsapp_last4')), '1234', 'الرقم باقٍ');
select is((select e.program from public.enrollments e where e.student_id = '51000000-0000-0000-0000-000000000001'), 'arabic_reading', 'البرنامج الفرعي عُدِّل');

-- ── الخطة الشهرية: صف لكل شهر، والسابقة باقية وسارية حتى تُعدَّل ──
select is((select (public.get_student_details('51000000-0000-0000-0000-000000000002') ->> 'month_plan')::int), 400, 'خطة الشهر الماضي سارية هذا الشهر');
select lives_ok($$ select public.teacher_save_student('51000000-0000-0000-0000-000000000002', 'طالب ثان', 'm', null, null, null, null, 200) $$,
  'المعلم يغيّر خطة هذا الشهر');
select is((select count(*)::int from public.student_month_plans where student_id = '51000000-0000-0000-0000-000000000002'), 2, 'خطة كل شهر مستقلة');
select is((select quarters from public.student_month_plans where student_id = '51000000-0000-0000-0000-000000000002'
            and month = (date_trunc('month', current_date) - interval '1 month')::date), 400, 'وخطة الشهر الماضي لم تُمحَ');

-- ── تنبيهات المعلم لطلابه وحدهم ──
create temp table a as select jsonb_array_elements(public.teacher_plan_alerts(null)) j;
select is((select count(*)::int from a), 2, 'التنبيهات لطلاب حلقاته وحدهم');
select is((select j ->> 'alert' from a where j ->> 'student_id' = '51000000-0000-0000-0000-000000000001'), 'increase', 'بلغ خطته (8 من 4): زيادة');
select is((select j ->> 'alert' from a where j ->> 'student_id' = '51000000-0000-0000-0000-000000000002'),
  case when extract(day from current_date)::int * 3 >= extract(day from (date_trunc('month', current_date) + interval '1 month - 1 day'))::int
       then 'decrease' end,
  'لا إنجاز وخطة 200: تخفيف بعد ثلث الشهر فقط');

-- ── الإضافة: التسجيل لطالب جديد في حلقته فقط ──
select throws_ok($$ select public.enroll_student('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000b', null, null, null) $$,
  'P0001', 'forbidden', 'لا يسجّل في حلقة غيره');
select lives_ok($$ select public.enroll_student('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', null, null, null) $$,
  'يسجّل الطالب الجديد في حلقته');
select is((select (r ->> 'rank')::int from jsonb_array_elements(public.student_circle_rank('51000000-0000-0000-0000-000000000001')) r), 1,
  'ترتيب الطالب في حلقته');

select * from finish();
rollback;
