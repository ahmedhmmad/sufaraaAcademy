-- مسح حضور طالب في يوم (طلب المالك 2026-12-08، 20261212000101): الضغطة الثانية على الحالة في التطبيق،
-- بعملية مزامنة student_attendance.clear، والتحقق كتسجيل الحضور.
begin;
select plan(9);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true),
         set_config('request.headers', '{"x-sufraa-role": "teacher"}', true)
$$;
create function pg_temp.op(p_id text, p_type text, p jsonb) returns jsonb language sql as $$
  select jsonb_build_object('op_id', p_id, 'op_type', p_type, 'payload', p)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم 2', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 40);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 40),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 40);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 40 from generate_series(1, 7) d;

create temp table t (k text, v jsonb);
grant all on t to authenticated;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into t select 'dev', public.register_device('android', '1.4.7', encode(decode(repeat('33', 32), 'hex'), 'base64'));
create function pg_temp.push(p jsonb) returns jsonb language sql as $$
  select public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, p)
$$;
create function pg_temp.clear(p_id text, p_students jsonb) returns jsonb language sql as $$
  select pg_temp.push(jsonb_build_array(pg_temp.op(p_id, 'student_attendance.clear', jsonb_build_object(
    'p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date, 'p_students', p_students, 'p_client_op_id', p_id))))
$$;

insert into t select 'p1', pg_temp.push(jsonb_build_array(
  pg_temp.op('0d000000-0000-0000-0000-000000000001', 'teacher_attendance.record',
             jsonb_build_object('p_client_op_id', '0d000000-0000-0000-0000-000000000001', 'p_work_date', current_date)),
  pg_temp.op('0d000000-0000-0000-0000-000000000002', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date, 'p_client_op_id', '0d000000-0000-0000-0000-000000000002',
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'absent'),
                                                             jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'present')))),
  pg_temp.op('0d000000-0000-0000-0000-000000000003', 'work.create',
             jsonb_build_object('p_student', '51000000-0000-0000-0000-000000000002', 'p_circle', 'c1000000-0000-0000-0000-00000000000a',
                                'p_work_date', current_date, 'p_kind', 'review', 'p_quarters', 4, 'p_client_op_id', '0d000000-0000-0000-0000-000000000003'))));
select is((select jsonb_agg(x ->> 'status') from t, jsonb_array_elements(v -> 'results') x where k = 'p1'),
  '["applied", "applied", "applied"]'::jsonb, 'التهيئة: غائب، وحاضر له عمل');

insert into t select 'c1', pg_temp.clear('0d000000-0000-0000-0000-000000000011', '["51000000-0000-0000-0000-000000000001"]');
select is((select v -> 'results' -> 0 ->> 'status' from t where k = 'c1'), 'applied', 'المسح بالمزامنة: مطبَّق');
select is((select (v -> 'results' -> 0 -> 'row' ->> 'cleared')::int from t where k = 'c1'), 1, 'مُسح سجل واحد');
reset role;
select is((select count(*)::int from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 0, 'فلا حضور له اليوم');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into t select 'c2', pg_temp.clear('0d000000-0000-0000-0000-000000000012', '["51000000-0000-0000-0000-000000000001"]');
select is((select v -> 'results' -> 0 -> 'row' ->> 'cleared' from t where k = 'c2'), '0', 'المسح بلا حضور مسجَّل لا يفشل');

insert into t select 'c3', pg_temp.clear('0d000000-0000-0000-0000-000000000013', '["51000000-0000-0000-0000-000000000002"]');
select is((select v -> 'results' -> 0 ->> 'status' from t where k = 'c3'), 'rejected', 'من رُصد له عمل اليوم لا يُمسح حضوره');
select is((select v -> 'results' -> 0 -> 'error' -> 'details' ->> 'reason' from t where k = 'c3'), 'student_has_work', 'بسبب student_has_work');
reset role;
select is((select count(*)::int from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000002'), 1, 'وحضوره باقٍ');

-- معلم ليس للحلقة
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select throws_ok($$ select public.clear_student_attendance('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000002']::uuid[]) $$,
  'P0001', 'forbidden', 'معلم حلقة أخرى: ممنوع');

reset role;
select * from finish();
rollback;
