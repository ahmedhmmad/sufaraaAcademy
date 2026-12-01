-- تقرير المعلم (قرار المالك 2026-12-01): الطالب القائم في المركز يُسجَّل في الحلقة بدل حساب ثانٍ،
-- ويُنقل من حلقة تحفيظ أخرى بموافقة الرافع، وتبقى دورته مع الحلقة.
begin;
select plan(16);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b9000000-0000-0000-0000-000000000001', 'مركز القائم', 'TEX', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('b9000000-0000-0000-0000-000000000002', 'معلم الحلقة', 'test.tex.teacher', 'staff'),
  ('b9000000-0000-0000-0000-000000000003', 'معلم آخر', 'test.tex.other', 'staff'),
  ('b9000000-0000-0000-0000-000000000004', 'ليان تجريبية', 'test.tex.a', 'student'),
  ('b9000000-0000-0000-0000-000000000005', 'سارة تجريبية', 'test.tex.b', 'student'),
  ('b9000000-0000-0000-0000-000000000006', 'هدى تجريبية', 'test.tex.c', 'student'),
  ('b9000000-0000-0000-0000-000000000007', 'إسلام تجريبية', 'test.tex.d', 'student');
insert into public.students (id, profile_id, home_center_id) values
  ('b9000000-0000-0000-0000-000000000014', 'b9000000-0000-0000-0000-000000000004', 'b9000000-0000-0000-0000-000000000001'),
  ('b9000000-0000-0000-0000-000000000015', 'b9000000-0000-0000-0000-000000000005', 'b9000000-0000-0000-0000-000000000001'),
  ('b9000000-0000-0000-0000-000000000016', 'b9000000-0000-0000-0000-000000000006', 'b9000000-0000-0000-0000-000000000001'),
  ('b9000000-0000-0000-0000-000000000017', 'b9000000-0000-0000-0000-000000000007', 'b9000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, programs) values
  ('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000001', 'حلقة الرفع', 'hifz', '{hifz}'),
  ('b9000000-0000-0000-0000-000000000022', 'b9000000-0000-0000-0000-000000000001', 'حلقة معلم آخر', 'hifz', '{hifz}');
insert into public.circles (id, center_id, name, type) values
  ('b9000000-0000-0000-0000-000000000023', 'b9000000-0000-0000-0000-000000000001', 'دورة تجريبية', 'course');
insert into public.center_memberships (user_id, center_id, role) values
  ('b9000000-0000-0000-0000-000000000002', 'b9000000-0000-0000-0000-000000000001', 'teacher'),
  ('b9000000-0000-0000-0000-000000000003', 'b9000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000002', 'main', '2026-09-01'),
  ('b9000000-0000-0000-0000-000000000022', 'b9000000-0000-0000-0000-000000000003', 'main', '2026-09-01');
-- سارة في حلقة معلم آخر، وهدى في دورة؛ وليان بلا حلقة
insert into public.enrollments (student_id, circle_id, center_id, start_date, program) values
  ('b9000000-0000-0000-0000-000000000015', 'b9000000-0000-0000-0000-000000000022', 'b9000000-0000-0000-0000-000000000001', '2026-09-01', 'hifz'),
  -- إسلام سُجِّلت في الحلقة اليوم، والتقرير للشهر الماضي
  ('b9000000-0000-0000-0000-000000000017', 'b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000001', current_date, 'hifz');
insert into public.enrollments (student_id, circle_id, center_id, start_date) values
  ('b9000000-0000-0000-0000-000000000016', 'b9000000-0000-0000-0000-000000000023', 'b9000000-0000-0000-0000-000000000001', '2026-09-01');

select pg_temp.login('b9000000-0000-0000-0000-000000000002');
set local role authenticated;
create temp table cs as select public.teacher_sheet_center_students('b9000000-0000-0000-0000-000000000021', (date_trunc('month', current_date) - interval '1 month')::date) as j;
select is(jsonb_array_length((select j from cs)), 4, 'طلاب المركز غير المسجلين في الحلقة');
select is((select x ->> 'other_circle' from cs, jsonb_array_elements(j) x where x ->> 'name' = 'سارة تجريبية'), 'حلقة معلم آخر', 'ويُذكر لمن في حلقة تحفيظ أخرى حلقتها');
select ok((select x ->> 'other_circle' from cs, jsonb_array_elements(j) x where x ->> 'name' = 'هدى تجريبية') is null, 'والدورة لا تُعد حلقة أخرى');
select is((select x ->> 'later' from cs, jsonb_array_elements(j) x where x ->> 'name' = 'إسلام تجريبية'), 'true', 'ومن سُجِّل في الحلقة بعد شهر التقرير يظهر');
select is(public.teacher_sheet_enroll_existing('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000017',
  (date_trunc('month', current_date) - interval '1 month')::date, 'hifz') ->> 'already', 'true', 'ولا يُسجَّل ثانية');

select is(public.teacher_sheet_enroll_existing('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000014',
  date_trunc('month', current_date)::date, 'hifz') ->> 'already', 'false', 'ليان تُسجَّل في الحلقة');
select throws_ok($$select public.teacher_sheet_enroll_existing('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000015',
  date_trunc('month', current_date)::date, 'hifz')$$, 'P0001', 'invalid_state', 'سارة لا تُنقل بلا موافقة');
select is(public.teacher_sheet_enroll_existing('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000015',
  date_trunc('month', current_date)::date, 'hifz', true) ->> 'already', 'false', 'وتُنقل بموافقة الرافع');
select is(public.teacher_sheet_enroll_existing('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000016',
  date_trunc('month', current_date)::date, 'hifz') ->> 'already', 'false', 'هدى تُضاف للحلقة بلا نقل');
reset role;

select is((select status from public.enrollments where student_id = 'b9000000-0000-0000-0000-000000000015' and circle_id = 'b9000000-0000-0000-0000-000000000022'),
  'transferred', 'تسجيل سارة السابق منقول');
select is((select count(*)::int from public.enrollments where student_id = 'b9000000-0000-0000-0000-000000000016' and status = 'active'), 2, 'وهدى في الدورة والحلقة معاً');
select is((select count(*)::int from public.enrollments where circle_id = 'b9000000-0000-0000-0000-000000000021' and status = 'active'), 4, 'الأربع في حلقة الرفع');
select is((select start_date from public.enrollments where student_id = 'b9000000-0000-0000-0000-000000000017'), (date_trunc('month', current_date) - interval '1 month')::date, 'وقُدِّم بدء تسجيل إسلام إلى شهر التقرير');
select is((select count(*)::int from public.enrollments where student_id = 'b9000000-0000-0000-0000-000000000017'), 1, 'بتسجيل واحد');

-- معلم حلقة أخرى لا يسجّل في حلقة غيره
select pg_temp.login('b9000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$select public.teacher_sheet_enroll_existing('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000014',
  date_trunc('month', current_date)::date, 'hifz')$$, 'P0001', 'forbidden', 'ولا يسجّل معلم في حلقة غيره');
select is(jsonb_array_length(public.teacher_sheet_center_students('b9000000-0000-0000-0000-000000000021')), 0, 'ولا يرى طلاب المركز لحلقة غيره');
reset role;

select * from finish();
rollback;
