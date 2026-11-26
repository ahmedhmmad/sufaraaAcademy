-- D185: حضور الطالب حالتان، و«لم يحفظ / لم يراجع» في سجل الحضور، وإعداد الملخص الشهري التلقائي
begin;
select plan(16);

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
create function pg_temp.att(p_items jsonb) returns jsonb language sql as $$
  select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', p_items)
$$;
create function pg_temp.missed(p_student uuid) returns text[] language sql as $$
  select missed from public.student_attendance where student_id = p_student and work_date = current_date
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', null);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select public.record_teacher_attendance();

-- (1) حالتان: النسخة المثبتة ترسل متأخر ومعذور فيُحفظان حاضراً، والقيد يرفض غيرهما
select pg_temp.att(jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'late'),
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'excused')));
select is((select array_agg(status order by student_id) from public.student_attendance), array['present', 'present'], 'متأخر ومعذور يُحفظان حاضراً');
reset role;
select is(pg_temp.err($$update public.student_attendance set status = 'sick'$$) like '%student_attendance_status_check%', true, 'والقيد حالتان');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;

-- (3) «لم يحفظ / لم يراجع»
select is((pg_temp.att(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present',
  'missed', jsonb_build_array('new_memorization', 'review')))) -> 'items' -> 0 -> 'missed'), '["new_memorization", "review"]'::jsonb, 'يُحفظ مع الحضور ويرجع في المخرج');
select is(pg_temp.missed('51000000-0000-0000-0000-000000000001'), array['new_memorization', 'review'], 'في سجل الحضور');
select pg_temp.att(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')));
select is(pg_temp.missed('51000000-0000-0000-0000-000000000001'), array['new_memorization', 'review'], 'بلا مفتاح missed يبقى المحفوظ (النسخة المثبتة والويب القديم)');
select is(pg_temp.err($$select pg_temp.att(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001',
  'status', 'present', 'missed', jsonb_build_array('reading'))))$$), 'validation_failed', 'نوع غير الحفظ والمراجعة يُرفض');
select is(pg_temp.err($$select pg_temp.att(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001',
  'status', 'present', 'missed', '"review"'::jsonb)))$$), 'validation_failed', 'ولا يُقبل إلا مصفوفة');
select is((public.list_circle_day('c1000000-0000-0000-0000-00000000000a') -> 'students' -> 0 -> 'attendance' -> 'missed'),
  '["new_memorization", "review"]'::jsonb, 'شاشة الحلقة تعرضه');

-- العمل من النوع نفسه يُسقطه، والغياب يمسحه
select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 4::numeric);
select is(pg_temp.missed('51000000-0000-0000-0000-000000000001'), array['new_memorization'], 'تسجيل مراجعة يُسقط «لم يراجع»');
select pg_temp.att(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present',
  'missed', jsonb_build_array('new_memorization', 'review'))));
select is(pg_temp.missed('51000000-0000-0000-0000-000000000001'), array['new_memorization'], 'ولا يُختار «لم يراجع» وله مراجعة مسجلة');
select pg_temp.att(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'present',
  'missed', jsonb_build_array('review'))));
select pg_temp.att(jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'absent')));
select is(pg_temp.missed('51000000-0000-0000-0000-000000000002'), '{}'::text[], 'الغائب بلا «لم يحفظ»');

-- لا يمسّ الإنجاز ولا يُحسب عملاً
select is((select count(*)::int from public.student_work where student_id = '51000000-0000-0000-0000-000000000002'), 0, 'لا سجل عمل لـ«لم يحفظ»');
reset role;

-- (4) الرسالة اليومية تحمله
insert into public.guardian_wa_queue (id, student_id, circle_id, center_id, work_date, due_at, requested_by) values
  ('9a000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a',
   'c0000000-0000-0000-0000-00000000000a', current_date, now(), 'a0000000-0000-0000-0000-000000000003');
select is(private.guardian_wa_payload('9a000000-0000-0000-0000-000000000001') -> 'missed', '["new_memorization"]'::jsonb, 'حمولة واتساب اليومية تحمل «لم يحفظ»');

-- إعداد الشهري التلقائي: مفعّل افتراضياً، ويغيّره مدير النظام وحده
select is(private.guardian_monthly_auto_enabled(), true, 'الشهري التلقائي مفعّل افتراضياً');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.set_guardian_monthly_auto(false)$$), 'forbidden', 'المعلم لا يغيّره');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((public.set_guardian_monthly_auto(false) ->> 'enabled')::boolean, false, 'ومدير النظام يوقفه');

select * from finish();
rollback;
