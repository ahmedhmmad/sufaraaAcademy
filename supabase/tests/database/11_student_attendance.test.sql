-- حضور الطلاب: سجل يومي بإدخال المعلم، لا يمنع تسجيل الأعمال، ويحترم الجدولة والإغلاق والعزل
begin;
select plan(23);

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
create function pg_temp.dow(p_off int) returns int language sql as $$ select extract(isodow from (now() at time zone 'UTC')::date + p_off)::int $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ب', 'teacher.bee', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', null),
  ('a0000000-0000-0000-0000-000000000013', 'طالب ب', 'student.bee', 'student', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي 1', null, 'guardian', '+2010001');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 60);
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', true);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c', current_date - 30);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select c, d, current_date - 30 from unnest(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000c']::uuid[]) c, generate_series(1, 7) d;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')))$$),
  'invalid_state|teacher_attendance_required', 'المعلم يقرّ بحضوره أولاً');
select public.record_teacher_attendance();

select is((public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present'),
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'late', 'note', 'تأخر 10 دقائق'))) ->> 'count')::int, 2, 'تسجيل حضور حلقة دفعة واحدة');
select is((select count(*)::int from public.student_attendance), 2, 'سجل لكل طالب');
select is((select status from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000002'), 'present', 'متأخر من النسخة القديمة يُحفظ حاضراً (D185)');

-- D55: الغائب لا يُرصد له عمل (يُسجَّل غيابه فقط)
select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'absent')));
select is((select status from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 'absent', 'التعديل يحدّث الحالة (سجل واحد لكل طالب في اليوم)');
select is((select count(*)::int from public.student_attendance), 2, 'دون تكرار');
select matches(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 4)$$),
  'invalid_state', 'الغائب لا يُسجَّل له عمل (D55)');

select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'sick')))$$), 'validation_failed', 'حالة غير صالحة');
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', '[]'::jsonb)$$), 'validation_failed', 'دفعة فارغة');
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000003', 'status', 'present')))$$),
  'invalid_state|student_not_enrolled_on_date', 'طالب غير مسجَّل في الحلقة');
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')), current_date + 1)$$), 'validation_failed', 'لا تاريخ مستقبلي');
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')), current_date - 1)$$), 'forbidden', 'المعلم لا يسجل يوماً سابقاً');
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000c',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000003', 'status', 'present')))$$), 'forbidden', 'ولا حلقة مركز آخر');
select is((select count(*)::int from public.student_attendance), 2, 'المعلم يرى حضور حلقته فقط');
select is((public.list_circle_day('c1000000-0000-0000-0000-00000000000a') -> 'students' -> 0 -> 'attendance' ->> 'status'), 'absent', 'شاشة الحلقة تعرض الحضور');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is((select count(*)::int from public.student_attendance), 0, 'معلم مركز آخر لا يرى');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000021');
set local role authenticated;
select is((select count(*)::int from public.student_attendance), 1, 'ولي الأمر يرى حضور ابنه فقط');
select is((public.get_student_attendance_summary('51000000-0000-0000-0000-000000000001') ->> 'absent')::int, 1, 'ملخص حضور الابن');
select is(pg_temp.err($$select public.get_student_attendance_summary('51000000-0000-0000-0000-000000000002')$$), 'forbidden', 'ولا ملخص طالب آخر');
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')))$$), 'forbidden', 'ولا يكتب');
reset role;

-- الإغلاق الإداري واليوم السابق للمدير
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'excused')), current_date - 1) ->> 'count')::int, 1, 'المدير (aal2) يسجل يوماً سابقاً');
select public.close_day('c0000000-0000-0000-0000-00000000000a', current_date, 'اختبار');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')))$$), 'forbidden', 'اليوم المغلق يمنع المعلم');
select is(pg_temp.err($$insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date, 'present', 'a0000000-0000-0000-0000-000000000003')$$),
  'permission denied for table student_attendance', 'لا كتابة مباشرة');

select * from finish();
rollback;
