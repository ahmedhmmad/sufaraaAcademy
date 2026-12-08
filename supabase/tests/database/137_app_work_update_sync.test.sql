-- تعديل عمل مرصود من تطبيق المعلم (work.update عبر apply_sync_ops، PR #194) بحمولة التطبيق نفسها:
-- p_quarters عشري (8.0)، والإصدار من نتيجة الإنشاء أو من اللقطة، واليوم الحالي ويوم سابق، وبدور الجلسة «معلم» (D185 (7)).
begin;
select plan(8);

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
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 40);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 40);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 40 from generate_series(1, 7) d;

create temp table t (k text, v jsonb);
grant all on t to authenticated;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into t select 'dev', public.register_device('android', '1.4.7', encode(decode(repeat('22', 32), 'hex'), 'base64'));
create function pg_temp.push(p jsonb) returns jsonb language sql as $$
  select public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, p)
$$;

-- اليوم وأمس: إقرار، وحضور، ومراجعة بموضع
insert into t select 'p1', pg_temp.push(jsonb_build_array(
  pg_temp.op('0f000000-0000-0000-0000-000000000001', 'teacher_attendance.record',
             jsonb_build_object('p_client_op_id', '0f000000-0000-0000-0000-000000000001', 'p_work_date', current_date)),
  pg_temp.op('0f000000-0000-0000-0000-000000000002', 'teacher_attendance.record',
             jsonb_build_object('p_client_op_id', '0f000000-0000-0000-0000-000000000002', 'p_work_date', current_date - 1)),
  pg_temp.op('0f000000-0000-0000-0000-000000000003', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date, 'p_client_op_id', '0f000000-0000-0000-0000-000000000003',
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')))),
  pg_temp.op('0f000000-0000-0000-0000-000000000004', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date - 1, 'p_client_op_id', '0f000000-0000-0000-0000-000000000004',
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')))),
  pg_temp.op('0f000000-0000-0000-0000-000000000005', 'work.create',
             jsonb_build_object('p_student', '51000000-0000-0000-0000-000000000001', 'p_circle', 'c1000000-0000-0000-0000-00000000000a',
                                'p_work_date', current_date, 'p_kind', 'review', 'p_quarters', 4.0, 'p_start_idx', 8, 'p_end_idx', 20,
                                'p_client_op_id', '0f000000-0000-0000-0000-000000000005')),
  pg_temp.op('0f000000-0000-0000-0000-000000000006', 'work.create',
             jsonb_build_object('p_student', '51000000-0000-0000-0000-000000000001', 'p_circle', 'c1000000-0000-0000-0000-00000000000a',
                                'p_work_date', current_date - 1, 'p_kind', 'review', 'p_quarters', 4.0, 'p_start_idx', 1, 'p_end_idx', 7,
                                'p_client_op_id', '0f000000-0000-0000-0000-000000000006'))));
select is((select jsonb_agg(x ->> 'status') from t, jsonb_array_elements(v -> 'results') x where k = 'p1'),
  '["applied", "applied", "applied", "applied", "applied", "applied"]'::jsonb, 'الإنشاء: اليوم وأمس');

-- تعديل عمل اليوم بالإصدار من نتيجة الإنشاء (عمل أُنشئ على الجهاز)
insert into t select 'u1', pg_temp.push(jsonb_build_array(pg_temp.op('0f000000-0000-0000-0000-000000000011', 'work.update', jsonb_build_object(
  'p_quarters', 8.0, 'p_start_idx', 8, 'p_end_idx', 30, 'p_clear_position', false, 'p_note', 'ممتاز',
  'p_work', (select v -> 'results' -> 4 -> 'row' ->> 'id' from t where k = 'p1'),
  'p_expected_version', (select (v -> 'results' -> 4 -> 'row' ->> 'version')::int from t where k = 'p1'),
  'p_work_op', '0f000000-0000-0000-0000-000000000005'))));
select is((select v -> 'results' -> 0 ->> 'status' from t where k = 'u1'), 'applied', 'تعديل عمل اليوم: مطبَّق');
select is((select v -> 'results' -> 0 -> 'row' ->> 'note' from t where k = 'u1'), 'ممتاز', 'بالملاحظة');
select is((select (v -> 'results' -> 0 -> 'row' ->> 'quarters')::numeric from t where k = 'u1'), 8::numeric, 'وبالمقدار العشري');

-- تعديل عمل الأمس بإصداره في اللقطة (العمل كما يعرضه التطبيق بعد تنزيلها)
insert into t select 'snap', public.teacher_offline_snapshot(((select v from t where k = 'dev') ->> 'device_id')::uuid);
insert into t select 'w0', (select w from t, jsonb_array_elements(v -> 'circles' -> 0 -> 'work') w where k = 'snap' and w ->> 'work_date' = (current_date - 1)::text);
select isnt((select v ->> 'version' from t where k = 'w0'), null, 'عمل اللقطة يحمل إصداره');
insert into t select 'u2', pg_temp.push(jsonb_build_array(pg_temp.op('0f000000-0000-0000-0000-000000000012', 'work.update', jsonb_build_object(
  'p_quarters', 6.0, 'p_start_idx', null, 'p_end_idx', null, 'p_clear_position', true, 'p_note', '',
  'p_work', (select v ->> 'id' from t where k = 'w0'), 'p_expected_version', (select (v ->> 'version')::int from t where k = 'w0')))));
select is((select v -> 'results' -> 0 ->> 'status' from t where k = 'u2'), 'applied', 'تعديل عمل يوم سابق: مطبَّق');
select is((select v -> 'results' -> 0 -> 'row' ->> 'start_idx' from t where k = 'u2'), null, 'ومسح الموضع');

-- تعديل ثانٍ بالإصدار الجديد من نتيجة الأول (تعديل مسلسل)
insert into t select 'u3', pg_temp.push(jsonb_build_array(pg_temp.op('0f000000-0000-0000-0000-000000000013', 'work.update', jsonb_build_object(
  'p_quarters', 2.5, 'p_clear_position', false, 'p_note', null,
  'p_work', (select v -> 'results' -> 0 -> 'row' ->> 'id' from t where k = 'u1'),
  'p_expected_version', (select (v -> 'results' -> 0 -> 'row' ->> 'version')::int from t where k = 'u1')))));
select is((select v -> 'results' -> 0 ->> 'status' from t where k = 'u3'), 'applied', 'تعديل ثانٍ بإصدار نتيجة الأول: مطبَّق');

reset role;
select * from finish();
rollback;
