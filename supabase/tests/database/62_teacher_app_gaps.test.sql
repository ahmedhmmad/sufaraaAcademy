-- تطبيق المعلم (D135، spec/50 §4): حضور بمعرّف عملية وإصدار، واليوم السابق كالأعمال (ت-2)، والأجهزة، والقراءات بمؤشر
begin;
select plan(28);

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

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ب', 'teacher.bee', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلم 2', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب ب', 'student.bee', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 60);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000005', 'assistant', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c', current_date - 30);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select c, d, current_date - 30 from unnest(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000c']::uuid[]) c, generate_series(1, 7) d;

-- اختبار في حالة الرصد مُختبِره المعلم 1، وآخر في مركز ب
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000002', 'درجة واحدة', 'monthly', 1,
   '{"items":[{"key":"all","label":"الدرجة","weight":100,"max":100}],"pass_mark":60}',
   '[{"min":60,"label":"ناجح"},{"min":0,"label":"راسب"}]');
insert into public.exams (id, title, kind, template_id, template_snapshot, circle_id, center_id, examiner_id, status, scheduled_at) values
  ('e9000000-0000-0000-0000-000000000001', 'اختبار الشهر', 'monthly', 'e1000000-0000-0000-0000-000000000002',
   (select jsonb_build_object('criteria', criteria, 'grade_bands', grade_bands) from public.evaluation_templates where id = 'e1000000-0000-0000-0000-000000000002'),
   'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'scoring', now()),
  ('e9000000-0000-0000-0000-000000000002', 'اختبار ب', 'monthly', 'e1000000-0000-0000-0000-000000000002',
   (select jsonb_build_object('criteria', criteria, 'grade_bands', grade_bands) from public.evaluation_templates where id = 'e1000000-0000-0000-0000-000000000002'),
   'c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'scoring', now());
insert into public.exam_candidates (exam_id, student_id) values
  ('e9000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001'),
  ('e9000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002');

-- ===== ب: معرّف العملية والإصدار =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select public.record_teacher_attendance();
create temp table r (k text, v jsonb);
grant all on r to authenticated;
insert into r select 'first', public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present'),
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'late')), null, '0f000000-0000-0000-0000-000000000001');
select is((select (v ->> 'count')::int from r where k = 'first'), 2, 'دفعة بمعرّف عملية');
select is((select v -> 'items' -> 0 ->> 'version' from r where k = 'first'), '1', 'المخرج يحمل إصدار كل سجل');
select is((public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'absent')), null, '0f000000-0000-0000-0000-000000000001') ->> 'duplicate')::boolean,
  true, 'إعادة المعرّف نفسه ترجع النتيجة المخزنة');
select is((select status from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 'present', 'ولا تطبّق الحمولة الجديدة (AC-T4)');
select is((select version from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 1, 'ولا ترفع الإصدار');
select is((public.list_circle_day('c1000000-0000-0000-0000-00000000000a') -> 'students' -> 0 -> 'attendance' ->> 'version'), '1', 'شاشة الحلقة تعرض الإصدار');
reset role;

-- المعلم المساعد يعدّل بعد قراءة المعلم 1
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select public.record_teacher_attendance();
select is((public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'excused', 'base_version', 1))) -> 'items' -> 0 ->> 'version'), '2',
  'تعديل بالإصدار الصحيح يرفعه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present', 'base_version', 1)))$$),
  'stale_version', 'إصدار قديم يُرفض بدل الاستبدال الصامت');
select is((select status from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 'excused', 'وتبقى حالة الآخر');
select is((public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present'))) ->> 'count')::int, 1,
  'بلا إصدار: السلوك القديم (الويب) كما هو');

-- ===== ج: اليوم السابق كالأعمال (ت-2) =====
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'present')), current_date - 1)$$),
  'forbidden', 'يوم سابق لم يقرّ فيه المعلم: مرفوض');
select public.record_teacher_attendance(null, current_date - 1);
select is((public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'present')), current_date - 1) ->> 'count')::int, 1,
  'يوم سابق أقرّ فيه المعلم ضمن النافذة: مسموح (D55)');
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'present')), current_date - 10)$$),
  'forbidden', 'خارج نافذة المركز (7 أيام): مرفوض');

-- ===== د: الأجهزة =====
create temp table dev (id uuid);
grant all on dev to authenticated;
insert into dev select (public.register_device('android', '0.1.0', encode(decode(repeat('ab', 32), 'hex'), 'base64'), 'tok-1') ->> 'device_id')::uuid;
select isnt((select id from dev), null, 'تسجيل الجهاز');
select is((public.register_device('android', '0.1.1', encode(decode(repeat('ab', 32), 'hex'), 'base64')) ->> 'device_id')::uuid, (select id from dev),
  'إعادة التسجيل بالمفتاح نفسه لا تنشئ جهازاً جديداً');
select is(pg_temp.err($$select public.register_device('android', '0.1.0', 'not-base64!')$$), 'validation_failed', 'مفتاح غير صالح');
select is(pg_temp.err($$select public.register_device('windows', '0.1.0', encode(decode(repeat('cd', 32), 'hex'), 'base64'))$$), 'validation_failed', 'منصة غير مدعومة');
select is((public.device_heartbeat((select id from dev), '0.1.1', 3, now() - interval '2 days') ->> 'revoked')::boolean, false, 'النبضة');
reset role;
select is((select pending_ops_reported from public.devices where id = (select id from dev)), 3, 'وتسجل العمليات المعلقة');
select is((select fcm_token from public.devices where id = (select id from dev)), 'tok-1', 'ورمز FCM');

-- مستخدم آخر على الهاتف نفسه يأخذ الرمز، ولا يأخذ مفتاح غيره
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.register_device('android', '0.1.0', encode(decode(repeat('ab', 32), 'hex'), 'base64'))$$),
  'conflict|device_key_taken', 'مفتاح مستخدم آخر لا يُنقل');
select public.register_device('android', '0.1.0', encode(decode(repeat('ef', 32), 'hex'), 'base64'), 'tok-1');
select is(pg_temp.err($$select public.device_heartbeat((select id from dev))$$), 'not_found', 'ولا نبضة لجهاز غيره');
reset role;
select is((select count(*)::int from public.devices where fcm_token = 'tok-1'), 1, 'رمز FCM لجهاز واحد فقط');
update public.devices set revoked_at = now(), revoke_reason = 'فقد' where id = (select id from dev);
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.device_heartbeat((select id from dev)) ->> 'revoked')::boolean, true, 'الجهاز الملغى يُبلَّغ في النبضة');

-- ===== هـ: القراءات بمؤشر =====
select is(jsonb_array_length(public.my_exams_to_score() -> 'items'), 1, 'اختباراتي بانتظار الرصد: مركزي فقط');
select is((public.my_exams_to_score() -> 'items' -> 0 ->> 'candidates')::int, 2, 'ومعه عدد المختبَرين');
select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4, null, null, null, null, null, null, gen_random_uuid());
select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 8, null, null, null, null, null, null, gen_random_uuid());
-- السجلان في معاملة واحدة بوقت إدخال واحد: نقدّم المراجعة ثانية ليكون الترتيب حتمياً
reset role;
update public.student_work set entered_at = entered_at + interval '1 second' where student_id = '51000000-0000-0000-0000-000000000001' and kind = 'review';
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.list_student_work('51000000-0000-0000-0000-000000000001', 1) -> 'items' -> 0 ->> 'kind', 'review', 'سجل الأعمال: الأحدث أولاً بصفحة من عنصر');
select is(public.list_student_work('51000000-0000-0000-0000-000000000001', 1,
  public.list_student_work('51000000-0000-0000-0000-000000000001', 1) ->> 'next_cursor') -> 'items' -> 0 ->> 'kind', 'new_memorization', 'والمؤشر يجلب التالي');
reset role;

select * from finish();
rollback;
