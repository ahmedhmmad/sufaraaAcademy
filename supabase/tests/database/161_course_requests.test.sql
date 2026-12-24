-- spec/125: صفة المعلم، وطلب الدورة باعتماد متدرّج، والواتساب، وتسجيل طلاب المركز في الدورة
begin;
select plan(51);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;
create function pg_temp.submit(p_name text, p_center uuid default 'c0000000-0000-0000-0000-00000000000a') returns jsonb language sql as $$
  select public.submit_course_request(p_center => p_center, p_program => 'b0000000-0000-0000-0000-000000000001', p_name => p_name,
    p_expected_students => 15, p_start_date => current_date + 7, p_end_date => current_date + 60, p_weekdays => array[1, 3],
    p_start_time => '16:00', p_end_time => '18:00')
$$;
create function pg_temp.act(p_request uuid, p_action text, p_comment text default null) returns jsonb language plpgsql as $$
declare w jsonb := public.get_course_request(p_request) -> 'workflow';
begin
  return public.act_on_approval((w ->> 'id')::uuid, (w ->> 'step_no')::int, (w ->> 'version')::int, p_action, p_comment);
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم تحفيظ', 'teach.hifz', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم دورات', 'teach.course', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000007', 'مدير الدورات', 'courses.head', 'staff'),
  ('a0000000-0000-0000-0000-000000000008', 'مدير الأكاديمية', 'director', 'staff'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب تحفيظ', '1000000002', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000007', 'courses_supervisor'),
  ('a0000000-0000-0000-0000-000000000008', 'academy_director');
insert into public.programs (id, name, type) values ('b0000000-0000-0000-0000-000000000001', 'دورة التجويد', 'course');
insert into public.center_programs (center_id, program_id) values ('c0000000-0000-0000-0000-00000000000a', 'b0000000-0000-0000-0000-000000000001');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 90);
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 60);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 60);

-- ---------------------------------------------------------------- صفة المعلم
select is(private.teaching_kinds_of('a0000000-0000-0000-0000-000000000003'), array['hifz'], 'التكليف بحلقة: تحفيظ');
select is(private.teaching_kinds_of('a0000000-0000-0000-0000-000000000004'), array['hifz'], 'بلا تكليف ولا صفة: تحفيظ');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(public.course_request_options(), '[]'::jsonb, 'معلم التحفيظ لا خيارات دورة له');
select is(pg_temp.err($$select pg_temp.submit('تجويد')$$) like '%forbidden%', true, 'ولا يطلب دورة');
select is(pg_temp.err($$select public.set_teaching_kinds('a0000000-0000-0000-0000-000000000004', array['course'])$$) like '%forbidden%', true,
  'المعلم لا يغيّر صفته');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is(public.set_teaching_kinds('a0000000-0000-0000-0000-000000000004', array['course']), array['course'], 'يغيّرها مشرف المركز');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(public.teacher_open_circle_options(), '[]'::jsonb, 'معلم الدورات لا يرى افتتاح حلقة');
select is(pg_temp.err($$select public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000a', p_name => 'حلقة')$$) like '%forbidden%', true,
  'ولا يفتتحها');
select is(jsonb_array_length(public.course_request_options() -> 0 -> 'programs'), 1, 'خيارات الدورة: برامج مركزه');

select is(pg_temp.err($$select public.submit_course_request(p_center => 'c0000000-0000-0000-0000-00000000000a', p_program => 'b0000000-0000-0000-0000-000000000001',
    p_expected_students => 5, p_start_date => current_date - 60, p_end_date => current_date - 10, p_weekdays => array[1],
    p_start_time => '16:00', p_end_time => '18:00')$$) like '%validation_failed%', true, 'دورة مضى تاريخ نهايتها مرفوضة');

-- ---------------------------------------------------------------- الطلب والاعتماد
create temp table req as select (pg_temp.submit('تجويد الفجر') ->> 'id')::uuid as id;
grant select on req to authenticated;
select is(public.get_course_request((select id from req)) ->> 'status', 'pending', 'أُرسل الطلب');
select is(public.get_course_request((select id from req)) -> 'workflow' ->> 'step_name', 'مشرف المركز', 'عند مشرف المركز');
reset role;
select is((select count(*)::int from public.circles where name = 'تجويد الفجر'), 0, 'لا دورة قبل الاعتماد');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000006' and entity_type = 'course_request'), 1,
  'وصل المشرف إشعار');
select is((select count(*)::int from public.staff_wa_queue where entity_type = 'course_request'), 0, 'ولا واتساب لخطوة المركز');

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(pg_temp.err($$select pg_temp.act((select id from req), 'approve')$$) like '%forbidden%', true, 'مدير الدورات لا يسبق المشرف');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is(pg_temp.err($$select pg_temp.act((select id from req), 'return_prev', 'سبب')$$) <> 'no_error', true, 'لا إعادة للسابقة');
select is(pg_temp.act((select id from req), 'approve') ->> 'current_step', '2', 'اعتمد المشرف');
reset role;
select is((select array_agg(user_id::text) from public.staff_wa_queue where entity_type = 'course_request'),
  array['a0000000-0000-0000-0000-000000000007'], 'واتساب لمدير الدورات');

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(pg_temp.act((select id from req), 'return', 'عدّل الأيام') ->> 'status', 'returned', 'أعاده للتعديل بسبب');
reset role;
select is((select status from public.course_requests where id = (select id from req)), 'returned', 'حالة الطلب معاد');
select is(private.course_request_at_department((select id from req)), false, 'ورسالته المعلَّقة صارت لاغية');

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(public.submit_course_request(p_id => (select id from req), p_center => null, p_program => 'b0000000-0000-0000-0000-000000000001',
    p_name => 'تجويد الفجر', p_expected_students => 2, p_start_date => current_date + 7, p_end_date => current_date + 60,
    p_weekdays => array[2], p_start_time => '16:00', p_end_time => '18:00') ->> 'status', 'pending', 'عدّله وأرسله');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select pg_temp.act((select id from req), 'approve');
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(pg_temp.act((select id from req), 'approve') ->> 'status', 'approved', 'اعتمده مدير الدورات');
reset role;
select is((select (type, capacity, recording_mode)::text from public.circles where name = 'تجويد الفجر'), '(course,2,weekly)',
  'أُنشئت دورة أسبوعية بسعتها');
select is((select array_agg(s.weekday::int) from public.circle_schedule_slots s join public.circles c on c.id = s.circle_id where c.name = 'تجويد الفجر'),
  array[2], 'بجدولها');
select is((select t.user_id::text from public.circle_teachers t join public.circles c on c.id = t.circle_id where c.name = 'تجويد الفجر' and t.kind = 'main'),
  'a0000000-0000-0000-0000-000000000004', 'ومعلمها صاحب الطلب');
select is((select count(*)::int from public.courses k join public.circles c on c.id = k.circle_id where c.name = 'تجويد الفجر'), 1, 'ولها سجل دورة');
select is((select count(*)::int from public.staff_wa_queue where user_id = 'a0000000-0000-0000-0000-000000000008' and kind = 'course_request_approved'), 1,
  'واتساب لمدير الأكاديمية');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000004' and kind = 'approval_approved'), 1,
  'وأُشعر المعلم');

-- ---------------------------------------------------------------- الإلغاء
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
create temp table req2 as select (pg_temp.submit('تجويد العصر') ->> 'id')::uuid as id;
grant select on req2 to authenticated;
select is(public.cancel_course_request((select id from req2)) ->> 'status', 'cancelled', 'يلغي طلبه قبل الاعتماد');
select is(pg_temp.err($$select public.cancel_course_request((select id from req))$$) like '%invalid_state%', true, 'ولا يلغي المعتمد');

-- ---------------------------------------------------------------- طلاب المركز
reset role;
create temp table crs as select id from public.circles where name = 'تجويد الفجر';
grant select on crs to authenticated;
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(public.teacher_find_student((select id from crs), '1000000002') -> 'student' ->> 'full_name', 'طالب تحفيظ',
  'يجد طالب مركزه وهو في حلقة تحفيظ');
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000002', (select id from crs), current_date, null)$$), 'no_error',
  'ويسجّله في دورته');
reset role;
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000002' and status = 'active'), 2,
  'ويبقى في حلقة التحفيظ');
select is(private.has_student_perm_for('a0000000-0000-0000-0000-000000000004', 'students.teacher_edit', '51000000-0000-0000-0000-000000000002'), false,
  'معلم الدورة لا يعدّل بيانات طالب التحفيظ');
select is(private.has_student_perm_for('a0000000-0000-0000-0000-000000000004', 'students.read', '51000000-0000-0000-0000-000000000002'), true,
  'ويقرؤه');
select is(private.has_student_perm_for('a0000000-0000-0000-0000-000000000003', 'students.teacher_edit', '51000000-0000-0000-0000-000000000002'), true,
  'ومعلم التحفيظ يعدّله كما كان');

select is(private.has_student_perm_for('a0000000-0000-0000-0000-000000000004', 'plans.manage', '51000000-0000-0000-0000-000000000002'), false,
  'ولا خطته');
select is(private.has_student_perm_for('a0000000-0000-0000-0000-000000000004', 'juz.confirm_completion', '51000000-0000-0000-0000-000000000002'), false,
  'ولا يؤكد أجزاءه');

-- ---------------------------------------------------------------- صفات قائمة الطاقم
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is(public.teaching_kinds_list(array['a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004']::uuid[]),
  jsonb_build_object('a0000000-0000-0000-0000-000000000003', array['hifz'], 'a0000000-0000-0000-0000-000000000004', array['course']),
  'مشرف المركز يقرأ صفات معلميه دفعة واحدة');
select pg_temp.login('a0000000-0000-0000-0000-000000000012');
select is(public.teaching_kinds_list(array['a0000000-0000-0000-0000-000000000003']::uuid[]), '{}'::jsonb, 'ولا يقرؤها الطالب');

-- ---------------------------------------------------------------- مشرف المركز معلماً لدورة
reset role;
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
update public.profiles set teaching_kinds = array['course'] where id = 'a0000000-0000-0000-0000-000000000006';
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
create temp table req3 as select (pg_temp.submit('تجويد المشرف') ->> 'id')::uuid as id;
grant select on req3 to authenticated;
select is(public.get_course_request((select id from req3)) -> 'workflow' ->> 'step_name', 'مدير قسم الدورات', 'طلب المشرف يتجاوز خطوته');
select is(pg_temp.err($$select pg_temp.act((select id from req3), 'approve')$$) like '%forbidden%', true, 'ولا يعتمد طلبه بنفسه');
reset role;
select is((select count(*)::int from public.circles where name = 'تجويد المشرف'), 0, 'ولا دورة قبل اعتماد مدير القسم');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(pg_temp.act((select id from req3), 'approve') ->> 'status', 'approved', 'فيعتمده مدير الدورات');

-- ---------------------------------------------------------------- مركز بلا مشرف
reset role;
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.center_programs (center_id, program_id) values ('c0000000-0000-0000-0000-00000000000b', 'b0000000-0000-0000-0000-000000000001');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is((select jsonb_object_agg(o ->> 'name', (o ->> 'has_supervisor')::boolean) from jsonb_array_elements(public.course_request_options()) o),
  '{"مركز أ": true, "مركز ب": false}'::jsonb, 'الخيارات تبيّن المركز بلا مشرف');
select is(pg_temp.err($$select pg_temp.submit('تجويد ب', 'c0000000-0000-0000-0000-00000000000b')$$) like '%invalid_state%', true,
  'لا طلب لمركز بلا مشرف');
reset role;
select is((select count(*)::int from public.course_requests where center_id = 'c0000000-0000-0000-0000-00000000000b'), 0, 'ولا يُحفظ شيء');

-- ---------------------------------------------------------------- الحذف النهائي لدورة أُنشئت من طلب
reset role;
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'مدير النظام', 'sys.admin', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select public.soft_delete_circles(array(select id from crs), 'دورة تجريبية');
select is(pg_temp.err($$select public.purge_deleted_circles(array(select id from crs))$$), 'no_error', 'تُحذف نهائياً دورة أُنشئت من طلب');
reset role;
select is((select (status, circle_id is null)::text from public.course_requests where id = (select id from req)), '(approved,t)',
  'ويبقى الطلب معتمداً بلا رابط');

select * from finish();
rollback;
