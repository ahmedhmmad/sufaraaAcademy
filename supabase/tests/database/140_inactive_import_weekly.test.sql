-- تعديل D244 (مراجعة 2): المتوقف والمنقطع لا يُفشلان رفع تقرير الشهر كله ولا الرصد الأسبوعي للحلقة كلها؛
-- يُتخطَّون ويُبلَّغ عنهم (رفع التقرير: تحذير برقم السطر في skipped، والأسبوعي: skipped بمعرّف الطالب).
begin;
select plan(9);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true),
         set_config('request.headers', '{"x-sufraa-role": "teacher"}', true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('be000000-0000-0000-0000-000000000001', 'مركز ب', 'CB140', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('be000000-0000-0000-0000-000000000002', 'معلم', 'test.140.teacher', 'staff'),
  ('be000000-0000-0000-0000-000000000004', 'طالب مسجّل', 'test.140.a', 'student'),
  ('be000000-0000-0000-0000-000000000005', 'طالب متوقف', 'test.140.b', 'student');
insert into public.students (id, profile_id, home_center_id) values
  ('be000000-0000-0000-0000-000000000014', 'be000000-0000-0000-0000-000000000004', 'be000000-0000-0000-0000-000000000001'),
  ('be000000-0000-0000-0000-000000000015', 'be000000-0000-0000-0000-000000000005', 'be000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, programs) values
  ('be000000-0000-0000-0000-000000000021', 'be000000-0000-0000-0000-000000000001', 'حلقة التقرير', 'hifz', '{hifz}'),
  ('be000000-0000-0000-0000-000000000022', 'be000000-0000-0000-0000-000000000001', 'حلقة أسبوعية', 'hifz', '{hifz}');
insert into public.center_memberships (user_id, center_id, role) values
  ('be000000-0000-0000-0000-000000000002', 'be000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('be000000-0000-0000-0000-000000000021', 'be000000-0000-0000-0000-000000000002', 'main', '2026-09-01'),
  ('be000000-0000-0000-0000-000000000022', 'be000000-0000-0000-0000-000000000002', 'main', '2026-09-01');
insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('be000000-0000-0000-0000-000000000014', 'be000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('be000000-0000-0000-0000-000000000015', 'be000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('be000000-0000-0000-0000-000000000014', 'be000000-0000-0000-0000-000000000022', '2026-09-01', 'hifz'),
  ('be000000-0000-0000-0000-000000000015', 'be000000-0000-0000-0000-000000000022', '2026-09-01', 'hifz');
update public.enrollments set attendance_state = 'paused', pause_reason = 'intermittent', state_since = '2026-09-15'
 where student_id = 'be000000-0000-0000-0000-000000000015';
update public.circles set recording_mode = 'weekly', recording_mode_since = '2026-09-01' where id = 'be000000-0000-0000-0000-000000000022';
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'be000000-0000-0000-0000-000000000022', d, '2026-09-01' from generate_series(1, 7) d;

create temp table rows_140 as select jsonb_build_array(
  jsonb_build_object('row', 11, 'student_id', 'be000000-0000-0000-0000-000000000014', 'program', 'hifz', 'review_quarters', 4, 'attendance', 18),
  jsonb_build_object('row', 12, 'student_id', 'be000000-0000-0000-0000-000000000015', 'program', 'hifz', 'review_quarters', 4, 'attendance', 3)) as v;
grant select on rows_140 to authenticated;
create temp table out_140 (k text, v jsonb);
grant all on out_140 to authenticated;

select pg_temp.login('be000000-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok($$ insert into out_140 select 'sheet', public.import_teacher_month_sheet('be000000-0000-0000-0000-000000000021', '2026-10-01',
  repeat('e', 64), 'تقرير.xlsx', null, (select v from rows_140)) $$, 'رفع التقرير لا يفشل كله بسبب طالب متوقف');
select lives_ok($$ insert into out_140 select 'week', public.record_weekly_attendance('be000000-0000-0000-0000-000000000022',
  '[{"student_id": "be000000-0000-0000-0000-000000000014", "days_present": 5, "days_absent": 0},
    {"student_id": "be000000-0000-0000-0000-000000000015", "days_present": 1, "days_absent": 4}]'::jsonb) $$,
  'والرصد الأسبوعي لا يفشل للحلقة كلها');
reset role;

select ok((select v -> 'skipped' from out_140 where k = 'sheet') @> '[{"row": 12, "reason": "enrollment_not_regular"}]'::jsonb,
  'تحذير برقم سطر المتوقف');
select is((select count(*)::int from public.student_work where student_id = 'be000000-0000-0000-0000-000000000015' and import_job_id is not null), 0,
  'لا عمل للمتوقف من التقرير');
select is((select count(*)::int from public.student_work where student_id = 'be000000-0000-0000-0000-000000000014' and import_job_id is not null), 1,
  'وعمل المسجّل يُحفظ');
select ok(not ((select v -> 'skipped' from out_140 where k = 'sheet') @> '[{"row": 11}]'::jsonb), 'ولا تحذير للمسجّل');
select is((select count(*)::int from public.weekly_attendance where student_id = 'be000000-0000-0000-0000-000000000015'), 0,
  'الأسبوعي: المتوقف يُتخطّى');
select ok((select v -> 'skipped' from out_140 where k = 'week') @> '[{"student_id": "be000000-0000-0000-0000-000000000015", "reason": "enrollment_not_regular"}]'::jsonb,
  'ويُبلَّغ عنه');
select is((select prosecdef from pg_proc where oid = 'private.work_refuse_inactive_state()'::regprocedure), false,
  'دالة منع الرصد بصلاحية المستدعي (M1)');

select * from finish();
rollback;
