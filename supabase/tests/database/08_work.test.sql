-- المرحلة 3 (خطة v2): الجدولة وحضور المعلم وأعمال الطلاب والتقدم وإتمام الجزء والإغلاق الإداري وعزل المراكز
begin;
select plan(86);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
-- نص الخطأ مع السبب (details.reason) أو 'no_error'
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

-- اليوم (بتوقيت UTC للمركزين) وأمس
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'UTC')::date $$;
create function pg_temp.dow(p_off int) returns int language sql as $$ select extract(isodow from pg_temp.today() + p_off)::int $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');

insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم 2', 'teacher.two', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000013', 'طالب ب', 'student.bee', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000014', 'طالب 4', 'student.four', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي 1', null, 'guardian', null, '+2010001'),
  ('a0000000-0000-0000-0000-000000000022', 'ولي ب', null, 'guardian', null, '+2010002');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 60),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true),
  ('a0000000-0000-0000-0000-000000000022', '51000000-0000-0000-0000-000000000003', true);
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ2', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c', current_date - 30),
  ('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', current_date - 30);
-- جدول: ح أ1 تنعقد اليوم وأمس وقبل أمس، وح أ2 اليوم فقط
insert into public.circle_schedule_slots (circle_id, weekday, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', pg_temp.dow(0), current_date - 30),
  ('c1000000-0000-0000-0000-00000000000a', pg_temp.dow(-1), current_date - 30),
  ('c1000000-0000-0000-0000-00000000000a', pg_temp.dow(-2), current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', pg_temp.dow(0), current_date - 30),
  ('c1000000-0000-0000-0000-00000000000c', pg_temp.dow(0), current_date - 30);
update public.centers set settings = '{"juz_quarters": 8}' where id = 'c0000000-0000-0000-0000-00000000000a';
-- هذا الاختبار لقاعدة الجدول نفسها: يُطفأ مفتاح «فتح الحلقات بلا جدول» (D171، مفعَّل عند النشر)
update public.app_settings set value = '{"open": false}' where key = 'circles_open';

-- ======================= الجدولة =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.set_circle_schedule('c1000000-0000-0000-0000-00000000000a', array[1,2])$$), 'forbidden',
  'المعلم لا يعدّل جدول الحلقة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.set_circle_schedule('c1000000-0000-0000-0000-00000000000a', array[8])$$), 'validation_failed', 'يوم أسبوع غير صالح');
select is(public.set_circle_schedule('c1000000-0000-0000-0000-00000000000b', array[pg_temp.dow(0), 3])::jsonb -> 'weekdays',
  (select jsonb_agg(w order by w) from unnest(array[pg_temp.dow(0), 3]) w), 'المدير يضبط أيام الحلقة');
select is(public.set_circle_schedule('c1000000-0000-0000-0000-00000000000b', array[pg_temp.dow(0)])::jsonb -> 'weekdays',
  jsonb_build_array(pg_temp.dow(0)), 'ويزيل يوماً');

-- ======================= حضور المعلم والبوابة =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.list_teacher_day() ->> 'work_enabled')::boolean, false, 'قبل الحضور: الأعمال مغلقة');
select is(jsonb_array_length(public.list_teacher_day() -> 'circles'), 1, 'وتظهر حلقته المجدولة اليوم');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4)$$),
  'invalid_state|teacher_attendance_required', 'لا تسجيل أعمال قبل إقرار الحضور');
select is((public.record_teacher_attendance() ->> 'already_recorded')::boolean, false, 'إقرار الحضور');
select is((public.record_teacher_attendance() ->> 'already_recorded')::boolean, true, 'إعادة الدخول لا تنشئ سجلاً ثانياً');
reset role;
select is((select count(*)::int from public.teacher_attendance where user_id = 'a0000000-0000-0000-0000-000000000003'), 1, 'سجل واحد في اليوم');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.list_teacher_day() ->> 'work_enabled')::boolean, true, 'بعد الحضور: تُفتح الأعمال');

-- ======================= تسجيل الأعمال =======================
select is((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4,
  p_client_op_id => '99000000-0000-0000-0000-000000000001') -> 'progress' ->> 'total_new_quarters')::numeric, 4::numeric, 'حفظ جديد ربع*4 = صفحة، ويدخل التقدم');
select is((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4,
  p_client_op_id => '99000000-0000-0000-0000-000000000001') -> 'progress' ->> 'total_new_quarters')::numeric, 4::numeric, 'إعادة الإرسال بنفس المعرّف لا تكرر السجل');
reset role;
select is((select count(*)::int from public.student_work where student_id = '51000000-0000-0000-0000-000000000001'), 1, 'سجل واحد فقط');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 8) -> 'progress' ->> 'total_review_quarters')::numeric, 8::numeric, 'المراجعة تُحسب مستقلة');
select is((select (public.get_student_progress('51000000-0000-0000-0000-000000000001') -> 'progress' ->> 'total_new_quarters')::numeric), 4::numeric, 'والمراجعة لا تزيد رصيد الحفظ');
-- الواجب وإنجازه لطالب آخر: سجل حفظ جديد واحد للطالب في اليوم (D69)
select is((public.create_work('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', 'new_assignment', 2, p_note => 'واجب الغد') ->> 'kind'), 'new_assignment', 'واجب جديد');
select is((public.get_student_progress('51000000-0000-0000-0000-000000000004') -> 'progress' ->> 'total_new_quarters')::numeric, 0::numeric, 'الواجب لا يزيد الرصيد');
select is(jsonb_array_length(public.get_student_progress('51000000-0000-0000-0000-000000000004') -> 'open_assignments'), 1, 'ويظهر في الواجبات المفتوحة');
select is((public.create_work('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 2,
  p_fulfills => (select id from public.student_work where kind = 'new_assignment' and student_id = '51000000-0000-0000-0000-000000000004')) -> 'progress' ->> 'total_new_quarters')::numeric,
  2::numeric, 'إنجاز الواجب سجل حفظ منفصل يزيد الرصيد');
select is(jsonb_array_length(public.get_student_progress('51000000-0000-0000-0000-000000000004') -> 'open_assignments'), 0, 'والواجب لم يعد مفتوحاً');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', 'review', 2,
  p_fulfills => (select id from public.student_work where kind = 'new_assignment' limit 1))$$), 'invalid_state|invalid_assignment_reference', 'الإنجاز يكون حفظاً جديداً فقط');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 0)$$), 'validation_failed', 'مقدار صفر مرفوض');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 2417)$$), 'validation_failed', 'أكبر من الحد المعقول (604 صفحات، D161) مرفوض');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 2, p_start_idx => 5)$$), 'validation_failed', 'موضع ناقص مرفوض');
select is((public.create_work('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', 'review', 2, p_start_idx => 1, p_end_idx => 7) ->> 'start_idx')::int, 1, 'الموضع القرآني اختياري ويُحفظ إن أُعطي');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 2, p_work_date => current_date + 1)$$), 'validation_failed', 'لا تاريخ مستقبلي');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 2, p_work_date => current_date - 1)$$), 'forbidden', 'المعلم لا يسجل يوماً سابقاً');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', 'review', 2)$$), 'invalid_state|student_not_enrolled_on_date', 'طالب غير مسجَّل في الحلقة');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c', 'review', 2)$$), 'forbidden', 'حلقة مركز آخر مرفوضة');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', 'review', 2)$$), 'forbidden', 'حلقة معلم آخر مرفوضة');
select is(pg_temp.err($$insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters)
  values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', current_date, 'review', 1)$$),
  'permission denied for table student_work', 'لا كتابة مباشرة على الجدول');

-- ======================= تعديل وإلغاء مع التدقيق =======================
select is((public.update_work((select id from public.student_work where kind = 'review' and quarters = 8), 1, p_quarters => 6) ->> 'quarters')::numeric, 6::numeric, 'المعلم يعدّل سجله');
reset role;
select is((select (old_values ->> 'quarters') || '>' || (new_values ->> 'quarters') from public.student_work_revisions order by id desc limit 1), '8.000>6.000', 'التعديل مدقَّق بالقيمتين');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.update_work((select id from public.student_work where kind = 'review' and quarters = 6), 1, p_quarters => 5)$$), 'stale_version', 'نسخة قديمة مرفوضة');
select is(pg_temp.err($$select public.update_work((select id from public.student_work where kind = 'review' and quarters = 6), 2, p_quarters => 2417)$$), 'validation_failed', 'تعديل بمقدار فوق الحد المعقول (D161)');
select is((public.void_work((select id from public.student_work where kind = 'review' and quarters = 6), 'خطأ إدخال', 2) -> 'progress' ->> 'total_review_quarters')::numeric, 0::numeric, 'الإلغاء يعيد حساب التقدم');
select is(pg_temp.err($$select public.void_work((select id from public.student_work where kind = 'review' and quarters = 6), 'مرة ثانية', 3)$$), 'invalid_state|work_is_voided', 'لا إلغاء مرتين');
select is(pg_temp.err($$select public.update_work((select id from public.student_work where kind = 'review' and quarters = 6), 3, p_quarters => 3)$$), 'invalid_state|work_is_voided', 'ولا تعديل لسجل ملغى');
reset role;
select is((select action from public.student_work_revisions where work_id = (select id from public.student_work where kind = 'review' and quarters = 6) order by id desc limit 1), 'void', 'الإلغاء في سجل التعديلات');

-- مشرف المركز يدخل سجلاً دون معلم، والمعلم لا يعدّل سجل غيره
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'review', 3) ->> 'teacher_id'), null, 'المشرف يسجل دون إسناد لمعلم');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.update_work((select id from public.student_work where student_id = '51000000-0000-0000-0000-000000000002' limit 1), 1, p_quarters => 2)$$), 'forbidden', 'المعلم لا يعدّل سجل غيره');

-- ======================= إتمام الجزء (الحد 8 أرباع في هذا المركز) =======================
select is((public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 10) -> 'progress' ->> 'juz_completion_pending')::boolean, false, 'بلوغ الحد يُنتقل به آلياً فلا ينتظر تأكيداً');
select is((select current_juz::int from public.student_progress where student_id = '51000000-0000-0000-0000-000000000002'), 2, 'ينتقل الطالب آلياً إلى الجزء التالي');
select is((select quarters_in_current_juz from public.student_progress where student_id = '51000000-0000-0000-0000-000000000002'), 2::numeric, 'ويُرحَّل الفائض كله إلى الجزء الجديد');
select is(pg_temp.err($$select public.confirm_juz_completion('51000000-0000-0000-0000-000000000002', 0)$$), 'invalid_state|juz_not_complete', 'لا تأكيد دون بلوغ الحد');
-- D69: لا سجل حفظ ثانٍ في اليوم، فيُعدَّل السجل نفسه (10 ← 13) ويتراكم الفائض في الجزء الجديد
select is((public.update_work((select id from public.student_work where student_id = '51000000-0000-0000-0000-000000000002' and kind = 'new_memorization'), 1, p_quarters => 13) -> 'progress' ->> 'quarters_in_current_juz')::numeric, 5::numeric, 'التراكم في الجزء الجديد');
select is(pg_temp.err($$select public.confirm_juz_completion('51000000-0000-0000-0000-000000000001', 0)$$), 'invalid_state|juz_not_complete', 'طالب لم يبلغ الحد');
select is(pg_temp.err($$select public.confirm_juz_completion('51000000-0000-0000-0000-000000000003', 0)$$), 'forbidden', 'ولا لطالب مركز آخر');
-- إلغاء سجل سبق تأكيد الجزء عليه: تُوسم المطابقة للمراجعة ولا تُحذف
select public.void_work((select id from public.student_work where student_id = '51000000-0000-0000-0000-000000000002' and quarters = 13), 'تصحيح', 2);
reset role;
select is((select inconsistent from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000002'), true, 'التأكيد السابق يُوسم للمراجعة بعد إلغاء ما بُني عليه');
select is((select count(*)::int from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000002'), 1, 'ولا يُحذف');

-- ======================= الإغلاق الإداري وتسجيل الأيام السابقة =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.close_day('c0000000-0000-0000-0000-00000000000a', current_date, 'اختبار')$$), 'forbidden', 'المشرف لا يغلق الأيام');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
set local role authenticated;
select is((public.close_day('c0000000-0000-0000-0000-00000000000a', pg_temp.today(), 'اختبار الإغلاق') ->> 'work_date')::date, pg_temp.today(), 'D77: المدير بلا MFA يغلق يوماً');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((select count(*)::int from public.day_closures where reopened_at is null), 1, 'الإغلاق مسجَّل مرة واحدة');
select is(pg_temp.err($$select public.close_day('c0000000-0000-0000-0000-00000000000a', pg_temp.today(), 'مرة ثانية')$$), 'conflict|day_already_closed', 'لا إغلاق مزدوج');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 1)$$), 'forbidden', 'اليوم المغلق: المعلم لا يسجل');
select is(pg_temp.err($$select public.update_work((select id from public.student_work where kind = 'new_assignment' limit 1), 1, p_note => 'x')$$), 'forbidden', 'ولا يعدّل');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 1) ->> 'quarters')::numeric, 1::numeric, 'المدير يصحح في اليوم المغلق');
select is((public.reopen_day((select id from public.day_closures limit 1), 'تمت المعالجة') ->> 'reopen_reason'), 'تمت المعالجة', 'فتح اليوم بسبب');
select is((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 1, p_work_date => pg_temp.today() - 1) ->> 'work_date')::date,
  pg_temp.today() - 1, 'المدير يسجل يوماً سابقاً دون شرط حضور المعلم (الصلاحية المستقلة)');
reset role;
select is((select entered_at::date from public.student_work where work_date = current_date - 1 limit 1), current_date, 'ويُحفظ تاريخ الإدخال منفصلاً عن تاريخ العمل');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
set local role authenticated;
select is((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 1, p_work_date => pg_temp.today() - 2) ->> 'work_date')::date,
  pg_temp.today() - 2, 'D77: بلا MFA يُسجَّل يوم سابق بالصلاحية');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 1, p_work_date => pg_temp.today() - 3)$$), 'invalid_state|circle_not_scheduled', 'يوم غير مجدول للحلقة');

-- ======================= عدم الانعقاد، والغياب المشتق والتصحيح =======================
select is(pg_temp.err($$select public.cancel_circle_day('c1000000-0000-0000-0000-00000000000a', pg_temp.today(), 'عطلة')$$), 'invalid_state|work_exists_on_day', 'لا إلغاء ليوم فيه أعمال');
select is((public.cancel_circle_day('c1000000-0000-0000-0000-00000000000b', pg_temp.today(), 'عطلة') ->> 'reason'), 'عطلة', 'عدم انعقاد حلقة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.record_teacher_attendance()$$), 'invalid_state|not_a_work_day', 'حلقة لم تنعقد: لا يوم عمل للمعلم الوحيد فيها');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select public.restore_circle_day('c1000000-0000-0000-0000-00000000000b', pg_temp.today());
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((select jsonb_agg(r ->> 'status' order by r ->> 'date') from jsonb_array_elements(public.list_teacher_attendance('a0000000-0000-0000-0000-000000000003', pg_temp.today() - 3, pg_temp.today())) r),
  jsonb_build_array(
    case when pg_temp.dow(-3) in (pg_temp.dow(-1), pg_temp.dow(-2), pg_temp.dow(0)) then 'absent' else 'not_due' end,
    'absent', 'absent', 'present'),
  'الغياب مشتق: يوم مجدول بلا حضور وبعده يوم حضور');
select is((select (r ->> 'derived_absence')::boolean from jsonb_array_elements(public.list_teacher_attendance('a0000000-0000-0000-0000-000000000003', pg_temp.today() - 1, pg_temp.today() - 1)) r), true, 'وسمة الغياب المشتق');
select is(pg_temp.err($$select public.correct_teacher_attendance('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.today() - 1, 'excused', 'انقطاع كهرباء')$$), 'forbidden', 'المعلم لا يصحح حضوره');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.correct_teacher_attendance('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.today() - 1, 'excused', 'انقطاع كهرباء')$$), 'forbidden', 'ولا مشرف المركز: التصحيح للإدارة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((public.correct_teacher_attendance('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.today() - 1, 'excused', 'انقطاع الكهرباء') ->> 'status'), 'excused', 'الإدارة تصحح حالة طارئة');
select is((select r ->> 'status' from jsonb_array_elements(public.list_teacher_attendance('a0000000-0000-0000-0000-000000000003', pg_temp.today() - 1, pg_temp.today() - 1)) r), 'excused', 'ويظهر في الحالة');

-- ======================= العزل والقراءة =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is((select count(*)::int from public.student_work), 0, 'معلم حلقة أخرى لا يرى أعمال حلقة زميله');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is((select count(*)::int from public.student_work), 0, 'مشرف مركز ب لا يرى مركز أ');
select is((select count(*)::int from public.teacher_attendance), 0, 'ولا حضور معلميه');
select is(pg_temp.err($$select public.list_circle_day('c1000000-0000-0000-0000-00000000000a')$$), 'forbidden', 'ولا شاشة حلقة مركز آخر');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select ok((select count(*) from public.student_work) > 0, 'ولي الأمر يرى أعمال ابنه');
select is((select count(distinct student_id)::int from public.student_work), 1, 'ابنه فقط');
select is(pg_temp.err($$select public.get_student_progress('51000000-0000-0000-0000-000000000002')$$), 'forbidden', 'ولا تقدم طالب غير ابنه');
select is(pg_temp.err($$select public.list_circle_day('c1000000-0000-0000-0000-00000000000a')$$), 'forbidden', 'ولا شاشة الحلقة (للطاقم فقط)');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 1)$$), 'forbidden', 'ولا يسجل أعمالاً');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000012');
set local role authenticated;
select is((select count(distinct student_id)::int from public.student_work), 1, 'الطالب يرى سجلاته هو فقط');
select is(pg_temp.err($$select public.list_circle_day('c1000000-0000-0000-0000-00000000000a')$$), 'forbidden', 'ولا زملاءه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(jsonb_array_length(public.list_circle_day('c1000000-0000-0000-0000-00000000000a') -> 'students'), 3, 'شاشة الحلقة للمعلم: طلابها');
select is((select count(*)::int from public.student_work_revisions) > 0, true, 'المعلم يرى سجل تعديلات طلابه');
select is((select count(*)::int from public.circle_schedule_slots), 3, 'ويرى جدول حلقته');

select * from finish();
rollback;
