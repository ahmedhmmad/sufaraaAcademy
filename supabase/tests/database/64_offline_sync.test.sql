-- F2 دون اتصال (spec/53، D140): اللقطة، والدفع بمعرّف العملية، والنافذة من مرساة الجهاز (ف-3)، والمرفوضات وإعادة التقديم (D11)
begin;
select plan(30);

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
-- عملية للدفع: {op_id, op_type, payload}
create function pg_temp.op(p_id text, p_type text, p jsonb) returns jsonb language sql as $$
  select jsonb_build_object('op_id', p_id, 'op_type', p_type, 'payload', p)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ب', 'teacher.bee', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب ب', 'student.bee', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 60);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 40),
  ('c1000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 40);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 40),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 40),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000c', current_date - 40);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select c, d, current_date - 40 from unnest(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000c']::uuid[]) c, generate_series(1, 7) d;
insert into public.circle_cancellations (circle_id, work_date, reason)
  values ('c1000000-0000-0000-0000-00000000000a', current_date + 3, 'عطلة');

create temp table t (k text, v jsonb);
grant all on t to authenticated;

-- ===== اللقطة =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into t select 'dev', public.register_device('android', '0.2.0', encode(decode(repeat('11', 32), 'hex'), 'base64'));
insert into t select 'snap', public.teacher_offline_snapshot(((select v from t where k = 'dev') ->> 'device_id')::uuid);
select is(jsonb_array_length((select v from t where k = 'snap') -> 'circles'), 1, 'اللقطة: حلقات المعلم فقط');
select is(jsonb_array_length((select v from t where k = 'snap') -> 'circles' -> 0 -> 'students'), 2, 'وطلابها');
select is(jsonb_array_length((select v from t where k = 'snap') -> 'circles' -> 0 -> 'slots'), 7, 'ومواعيدها');
select is((select v from t where k = 'snap') -> 'circles' -> 0 -> 'cancellations' -> 0 ->> 'work_date', (current_date + 3)::text, 'والإلغاءات القادمة');
select is((select (v ->> 'backdate_days')::int from t where k = 'snap'), 7, 'ونافذة المركز');
reset role;
select isnt((select sync_anchor_at from public.devices where id = ((select v from t where k = 'dev') ->> 'device_id')::uuid), null, 'اللقطة تضبط مرساة الجهاز');

-- ===== الدفع =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into t select 'push1', public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, jsonb_build_array(
  pg_temp.op('0e000000-0000-0000-0000-000000000001', 'teacher_attendance.record',
             jsonb_build_object('p_client_op_id', '0e000000-0000-0000-0000-000000000001', 'p_work_date', current_date)),
  pg_temp.op('0e000000-0000-0000-0000-000000000002', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date, 'p_client_op_id', '0e000000-0000-0000-0000-000000000002',
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present')))),
  pg_temp.op('0e000000-0000-0000-0000-000000000003', 'work.create',
             jsonb_build_object('p_student', '51000000-0000-0000-0000-000000000001', 'p_circle', 'c1000000-0000-0000-0000-00000000000a',
                                'p_work_date', current_date, 'p_kind', 'new_memorization', 'p_quarters', 4, 'p_client_op_id', '0e000000-0000-0000-0000-000000000003'))));
select is((select jsonb_agg(x ->> 'status') from t, jsonb_array_elements(v -> 'results') x where k = 'push1'), '["applied", "applied", "applied"]'::jsonb,
  'دفعة بالترتيب: الإقرار ثم الحضور ثم الرصد');
insert into t select 'push2', public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, jsonb_build_array(
  pg_temp.op('0e000000-0000-0000-0000-000000000003', 'work.create',
             jsonb_build_object('p_student', '51000000-0000-0000-0000-000000000001', 'p_circle', 'c1000000-0000-0000-0000-00000000000a',
                                'p_work_date', current_date, 'p_kind', 'new_memorization', 'p_quarters', 4, 'p_client_op_id', '0e000000-0000-0000-0000-000000000003'))));
select is((select v -> 'results' -> 0 ->> 'status' from t where k = 'push2'), 'duplicate', 'إعادة الدفعة بعد انقطاع: duplicate (S1)');
select isnt((select v -> 'results' -> 0 -> 'row' from t where k = 'push2'), null, 'مع النتيجة المخزنة');
reset role;
select is((select count(*)::int from public.student_work where student_id = '51000000-0000-0000-0000-000000000001'), 1, 'ولا سجل مكرر');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, jsonb_build_array(
  pg_temp.op('0e000000-0000-0000-0000-000000000004', 'work.create', jsonb_build_object('p_student', 'not-a-uuid')))) -> 'results' -> 0 ->> 'status'),
  'invalid', 'حمولة تالفة: invalid لا إعادة');
select is((public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, jsonb_build_array(
  pg_temp.op('0e000000-0000-0000-0000-000000000005', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date,
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'absent', 'base_version', 9)))))) -> 'results' -> 0 ->> 'status'),
  'conflict', 'حضور غيّره غيرك بعد اللقطة: conflict (ف-4)');

-- ===== المرفوض: يوم خارج النافذة وحلقة ليست له =====
insert into t select 'push3', public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, jsonb_build_array(
  pg_temp.op('0e000000-0000-0000-0000-000000000006', 'teacher_attendance.record', jsonb_build_object('p_work_date', current_date - 12)),
  pg_temp.op('0e000000-0000-0000-0000-000000000007', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date - 12,
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'present')))),
  pg_temp.op('0e000000-0000-0000-0000-000000000008', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000c', 'p_work_date', current_date,
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000003', 'status', 'present'))))));
select is((select jsonb_agg(x ->> 'status') from t, jsonb_array_elements(v -> 'results') x where k = 'push3'), '["rejected", "rejected", "rejected"]'::jsonb,
  'خارج النافذة وحلقة غيره: مرفوضة لا ضائعة');
reset role;
select is(private.teacher_backdate_days('c0000000-0000-0000-0000-00000000000a'), 7, 'والنافذة الإضافية لا تبقى بعد الدفع');
select is((select count(*)::int from public.sync_rejections), 3, 'المرفوضات محفوظة');
select is((select center_id::text from public.sync_rejections where op_id = '0e000000-0000-0000-0000-000000000008'), 'c0000000-0000-0000-0000-00000000000b',
  'ومنسوبة لمركز السجل');

-- ===== ف-3: النافذة من مرساة الجهاز =====
update public.devices set sync_anchor_at = now() - interval '10 days' where id = ((select v from t where k = 'dev') ->> 'device_id')::uuid;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into t select 'push4', public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, jsonb_build_array(
  pg_temp.op('0e000000-0000-0000-0000-000000000009', 'teacher_attendance.record', jsonb_build_object('p_work_date', current_date - 12)),
  pg_temp.op('0e000000-0000-0000-0000-00000000000a', 'student_attendance.record',
             jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-00000000000a', 'p_work_date', current_date - 12,
                                'p_items', jsonb_build_array(jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000002', 'status', 'present')))),
  pg_temp.op('0e000000-0000-0000-0000-00000000000b', 'teacher_attendance.record', jsonb_build_object('p_work_date', current_date - 20))));
select is((select jsonb_agg(x ->> 'status') from t, jsonb_array_elements(v -> 'results') x where k = 'push4'), '["applied", "applied", "rejected"]'::jsonb,
  'جهاز انقطع 10 أيام: يُقبل ما لا يسبق «المرساة − 7»، ويُرفض الأقدم');

-- ===== الأجهزة =====
select is(pg_temp.err($$select public.apply_sync_ops('00000000-0000-0000-0000-0000000000ff', '[]')$$), 'not_found', 'جهاز غير مسجل له');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
insert into t select 'devb', public.register_device('android', '0.2.0', encode(decode(repeat('22', 32), 'hex'), 'base64'));
select is(pg_temp.err($$select public.apply_sync_ops(((select v from t where k = 'dev') ->> 'device_id')::uuid, '[]')$$), 'not_found', 'ولا يدفع على جهاز غيره');
select is((public.apply_sync_ops(((select v from t where k = 'devb') ->> 'device_id')::uuid, jsonb_build_array(
  pg_temp.op('0e000000-0000-0000-0000-000000000003', 'teacher_attendance.record', '{}'))) -> 'results' -> 0 ->> 'status'),
  'invalid', 'ولا يأخذ معرّف عملية غيره');
reset role;
update public.devices set revoked_at = now() where id = ((select v from t where k = 'devb') ->> 'device_id')::uuid;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.apply_sync_ops(((select v from t where k = 'devb') ->> 'device_id')::uuid, '[]')$$), 'device_revoked', 'الجهاز الملغى لا يدفع');
reset role;

create temp table rej as select op_id::text as op, id from public.sync_rejections;
grant all on rej to authenticated;

-- ===== من يرى المرفوض =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(jsonb_array_length(public.list_sync_rejections()), 4, 'المرسل يرى مرفوضاته');
select is(pg_temp.err(format('select public.resubmit_sync_rejection(%L, 1)', (select id from rej where op = '0e000000-0000-0000-0000-000000000007'))),
  'forbidden', 'ولا يعيد تقديمها بنفسه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is((select jsonb_agg(x ->> 'op_id') from jsonb_array_elements(public.list_sync_rejections()) x), '["0e000000-0000-0000-0000-000000000008"]'::jsonb,
  'مشرف ب يرى مرفوضات مركزه فقط');
reset role;

-- ===== إعادة التقديم (BR-2.14) =====
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err(format('select public.resubmit_sync_rejection(%L, 1)', (select id from rej where op = '0e000000-0000-0000-0000-000000000006'))),
  'invalid_state|not_resubmittable', 'إقرار المعلم لا يُعاد باسم غيره');
select is((public.resubmit_sync_rejection((select id from rej where op = '0e000000-0000-0000-0000-000000000008'), 1) ->> 'status'),
  'resubmitted', 'المدير يعيد التقديم باسمه');
reset role;
select is((select entered_by::text from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000003'), 'a0000000-0000-0000-0000-000000000001',
  'والسجل الجديد باسم المُعيد');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err(format('select public.resubmit_sync_rejection(%L, 2)', (select id from rej where op = '0e000000-0000-0000-0000-000000000008'))),
  'invalid_state|rejection_already_handled', 'ولا يُعاد المرفوض مرتين');
select is(pg_temp.err(format('select public.dismiss_sync_rejection(%L, %L, 1)', (select id from rej where op = '0e000000-0000-0000-0000-000000000006'), ' ')),
  'validation_failed', 'الإغلاق يتطلب سبباً');
select is((public.dismiss_sync_rejection((select id from rej where op = '0e000000-0000-0000-0000-000000000006'), 'صُحّح من حضور المعلمين', 1) ->> 'status'),
  'dismissed', 'والإغلاق بسبب');
reset role;

select * from finish();
rollback;
