-- D186 (spec/79): المعلم يفتتح حلقة تحفيظ في مركزه، ويضيف إليها طالب مركزه غير المسجَّل بالبحث برقم الهوية
begin;
select plan(24);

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

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, national_id_hash) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teach.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teach.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف أ', 'sup.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب منسحب', '1000000001', 'student', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب في حلقة', '1000000002', 'student', null),
  ('a0000000-0000-0000-0000-000000000013', 'طالب مركز ب', '1000000003', 'student', null),
  ('a0000000-0000-0000-0000-000000000014', 'طالب ببصمة', 'stud.hash', 'student', repeat('ab', 32));
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 90),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 90),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 90),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a', current_date - 90);
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة قديمة', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة زميل', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 60);
insert into public.enrollments (student_id, circle_id, start_date, status, end_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 80, 'ended', current_date - 10);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000b', current_date - 60);

-- ---------------------------------------------------------------- الفتح
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;

select is(jsonb_array_length(public.teacher_open_circle_options()), 1, 'الخيارات: مركز المعلم وحده');
select is(public.teacher_open_circle_options() -> 0 ->> 'name', 'مركز أ', 'والمركز هو مركز عضويته');

select is(pg_temp.err($$select public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000b', p_name => 'حلقة ب')$$) like '%forbidden%', true,
  'لا يفتح في مركز ليس عضواً فيه');
select is(pg_temp.err($$select public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000a', p_name => 'حلقة', p_programs => array['course'])$$) like '%validation_failed%', true,
  'برامج غير برامج التحفيظ مرفوضة');
select is(pg_temp.err($$select public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000a', p_name => 'حلقة', p_weekdays => array[0])$$) like '%validation_failed%', true,
  'أيام الجدول 1..7');
select is(pg_temp.err($$select public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000a', p_name => 'حلقة زميل')$$) like '%conflict%', true,
  'الاسم فريد داخل المركز');

create temp table opened as
  select public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000a', p_name => 'حلقة الفجر', p_gender => 'm',
    p_level => 'مبتدئ', p_capacity => 20, p_programs => array['hifz', 'tathbeet'], p_weekdays => array[1, 3, 5],
    p_delivery_mode => 'hybrid', p_location => 'المسجد', p_meeting_link => 'https://meet.example/x',
    p_client_op_id => 'e0000000-0000-0000-0000-000000000001') as r;
grant select on opened to authenticated;

select is((select r ->> 'name' from opened), 'حلقة الفجر', 'فُتحت الحلقة');
reset role;
select is((select type from public.circles where id = (select (r ->> 'id')::uuid from opened)), 'hifz', 'نوعها تحفيظ');
select is((select (gender, level, capacity, delivery_mode, location)::text from public.circles where id = (select (r ->> 'id')::uuid from opened)),
  '(m,مبتدئ,20,hybrid,المسجد)', 'بحقولها كاملة');
select is((select programs from public.circles where id = (select (r ->> 'id')::uuid from opened)), private.hifz_circle_programs(), 'وبرامجها كل برامج التحفيظ (D229)');
select is((select array_agg(weekday::int order by weekday) from public.circle_schedule_slots where circle_id = (select (r ->> 'id')::uuid from opened) and valid_to is null),
  array[1, 3, 5], 'وجدولها');
select is((select user_id from public.circle_teachers where circle_id = (select (r ->> 'id')::uuid from opened) and kind = 'main' and valid_to is null),
  'a0000000-0000-0000-0000-000000000003'::uuid, 'والمعلم معلمها الرئيسي');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000006' and kind = 'circle_opened_by_teacher'), 1,
  'أُشعِر مشرف المركز');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000a', p_name => 'حلقة الفجر',
  p_client_op_id => 'e0000000-0000-0000-0000-000000000001') ->> 'id', (select r ->> 'id' from opened), 'إعادة الإرسال تعيد الحلقة نفسها');
select is(private.has_circle_perm('students.teacher_edit', (select (r ->> 'id')::uuid from opened)), true, 'ويضيف طلاباً لحلقته الجديدة');
select is(private.has_permission('circles.manage', 'c0000000-0000-0000-0000-00000000000a', 'hifz'), false, 'ولا يملك circles.manage');

-- ---------------------------------------------------------------- البحث والتسجيل
select is(public.teacher_find_student((select (r ->> 'id')::uuid from opened), '1000000001', null) -> 'student' ->> 'last_circle', 'حلقة قديمة',
  'يجد المنسحب باسم الدخول = رقم الهوية، مع آخر حلقة');
select is(public.teacher_find_student((select (r ->> 'id')::uuid from opened), null, repeat('ab', 32)) -> 'student' ->> 'full_name', 'طالب ببصمة',
  'ويجده ببصمة رقم الهوية');
select is(public.teacher_find_student((select (r ->> 'id')::uuid from opened), '1000000002', null) -> 'student' ->> 'current_circle', 'حلقة زميل',
  'طالب في حلقة أخرى بالمركز: يُعاد باسم حلقته (D300)');
select is(public.teacher_find_student((select (r ->> 'id')::uuid from opened), '1000000003', null) ->> 'reason', 'other_center_transfer',
  'وطالب مركز آخر يُطلب نقله (D300)');
select is(pg_temp.err($$select public.teacher_find_student('c1000000-0000-0000-0000-00000000000b', '1000000001', null)$$) like '%forbidden%', true,
  'لا يبحث في حلقة زميله');

select is(public.enroll_student(p_student => '51000000-0000-0000-0000-000000000001', p_circle => (select (r ->> 'id')::uuid from opened),
  p_client_op_id => 'e0000000-0000-0000-0000-000000000002') ->> 'status', 'active', 'يسجّل المنسحب في حلقته');
select is(pg_temp.err($$select public.enroll_student(p_student => '51000000-0000-0000-0000-000000000002', p_circle => (select (r ->> 'id')::uuid from opened), p_client_op_id => 'e0000000-0000-0000-0000-000000000003')$$), 'no_error',
  'ويسجّل طالب حلقة أخرى بالمركز فيُنقل (D300)');
reset role;

-- ---------------------------------------------------------------- سحب الصلاحية (D160)
insert into public.user_permission_denials (user_id, permission, created_by) values
  ('a0000000-0000-0000-0000-000000000003', 'circles.teacher_open', 'a0000000-0000-0000-0000-000000000006');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.teacher_open_circle(p_center => 'c0000000-0000-0000-0000-00000000000a', p_name => 'حلقة العصر')$$) like '%forbidden%', true,
  'بعد سحب الصلاحية لا يفتح');
reset role;

select * from finish();
rollback;
