-- قرار المالك 2026-12-08 (يعدّل D244): «متوقف (متقطّع)» لا يُسجَّل له حضور ولا عمل، كالمتوقف إجازةً والمنقطع.
begin;
select plan(7);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true),
         set_config('request.headers', '{"x-sufraa-role": "teacher"}', true)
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
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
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
update public.enrollments set attendance_state = 'paused', pause_reason = 'intermittent', state_since = current_date - 5
 where student_id = '51000000-0000-0000-0000-000000000001';
insert into public.teacher_attendance (user_id, center_id, work_date, status)
  values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', current_date, 'present');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
-- والمتخطَّى يُعاد في skipped (مراجعة 3: فيعلّم التطبيق العملية للمراجعة بدل نجاحها بصمت)
select is(public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  '[{"student_id": "51000000-0000-0000-0000-000000000001", "status": "present"}, {"student_id": "51000000-0000-0000-0000-000000000002", "status": "present"}]'::jsonb) -> 'skipped',
  '["51000000-0000-0000-0000-000000000001"]'::jsonb, 'التسجيل الجماعي لا يفشل بسبب المتقطّع، ويُبلغ عنه');
select isnt(pg_temp.err($$ select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 4) $$),
  'no_error', 'ولا يُرصد له عمل');
select lives_ok($$ select public.record_circle_activity('c1000000-0000-0000-0000-00000000000a', 'نشاط', array['51000000-0000-0000-0000-000000000002']::uuid[]) $$,
  'نشاط الحلقة يتخطاه');
reset role;
select is((select count(*)::int from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 0,
  'لا حضور للمتقطّع (يُتخطّى بصمت)');
select is((select count(*)::int from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000002'), 1, 'والمسجّل يُسجَّل');

-- قرار المالك 2026-12-08: «حاضر» للمتقطّع يعيده «مسجّلاً» بتأكيد؛ التطبيق يضع تغيير الحالة قبل الحضور في الطابور (FIFO)
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(private.sync_dispatch('enrollment_state.set', jsonb_build_object(
  'p_enrollment', (select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'),
  'p_state', 'regular', 'p_reason', 'عاد إلى الحضور')) ->> 'changed', 'true', 'العملية الأولى: إعادته مسجّلاً');
set local role authenticated;
select public.record_student_attendance('c1000000-0000-0000-0000-00000000000a',
  '[{"student_id": "51000000-0000-0000-0000-000000000001", "status": "present"}]'::jsonb);
reset role;
select is((select count(*)::int from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 1,
  'ثم يُسجَّل حضوره');

select * from finish();
rollback;
