-- D303 م-2 (spec/135 ب-4): ما لم يُحفظ من تقرير المعلم يبقى ظاهراً حتى يُستكمل
begin;
select plan(19);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('ca000000-0000-0000-0000-000000000001', 'مركز الصفوف', 'SUR', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('ca000000-0000-0000-0000-000000000002', 'معلم الصفوف', 'test.sur.teacher', 'staff'),
  ('ca000000-0000-0000-0000-000000000003', 'معلم غيره', 'test.sur.other', 'staff'),
  ('ca000000-0000-0000-0000-000000000004', 'طالب محفوظ', 'test.sur.a', 'student'),
  ('ca000000-0000-0000-0000-000000000005', 'طالب ساقط', 'test.sur.b', 'student'),
  ('ca000000-0000-0000-0000-000000000006', 'طالب حلقة أخرى', 'test.sur.c', 'student');
insert into public.students (id, profile_id, home_center_id) select ('ca000000-0000-0000-0000-00000000001' || n)::uuid, ('ca000000-0000-0000-0000-00000000000' || n)::uuid, 'ca000000-0000-0000-0000-000000000001' from generate_series(4, 6) n;
insert into public.circles (id, center_id, name, type, programs) values
  ('ca000000-0000-0000-0000-000000000021', 'ca000000-0000-0000-0000-000000000001', 'حلقة الصفوف', 'hifz', '{hifz}'),
  ('ca000000-0000-0000-0000-000000000022', 'ca000000-0000-0000-0000-000000000001', 'حلقة غيرها', 'hifz', '{hifz}');
insert into public.center_memberships (user_id, center_id, role) values
  ('ca000000-0000-0000-0000-000000000002', 'ca000000-0000-0000-0000-000000000001', 'teacher'),
  ('ca000000-0000-0000-0000-000000000003', 'ca000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('ca000000-0000-0000-0000-000000000021', 'ca000000-0000-0000-0000-000000000002', 'main', '2026-09-01'),
  ('ca000000-0000-0000-0000-000000000022', 'ca000000-0000-0000-0000-000000000003', 'main', '2026-09-01');
insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('ca000000-0000-0000-0000-000000000014', 'ca000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('ca000000-0000-0000-0000-000000000015', 'ca000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('ca000000-0000-0000-0000-000000000016', 'ca000000-0000-0000-0000-000000000022', '2026-09-01', 'hifz');

create function pg_temp.up(p_sha text, p_file text, p_rows jsonb, p_unsaved jsonb) returns jsonb language sql as $$
  select public.import_teacher_month_sheet('ca000000-0000-0000-0000-000000000021', '2026-10-01', repeat(p_sha, 64), p_file, null, p_rows, p_unsaved) $$;
create function pg_temp.row_(p_n int, p_student text, p_name text) returns jsonb language sql as $$
  select jsonb_build_object('row', p_n, 'student_id', 'ca000000-0000-0000-0000-0000000000' || p_student, 'name', p_name, 'review_quarters', 4) $$;
create function pg_temp.rep() returns uuid language sql security definer as $$ select id from public.monthly_reports where circle_id = 'ca000000-0000-0000-0000-000000000021' and period = '2026-10-01' $$;
create function pg_temp.names() returns text language sql as $$
  select string_agg(x ->> 'name', '|' order by n) from jsonb_array_elements(public.monthly_report_unsaved(pg_temp.rep()) -> 'rows') with ordinality t(x, n) $$;

select pg_temp.login('ca000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((pg_temp.up('a', 'ملف1.xlsx', jsonb_build_array(pg_temp.row_(11, '14', 'طالب محفوظ')), jsonb_build_array(
  jsonb_build_object('row', 12, 'student_id', 'ca000000-0000-0000-0000-000000000015', 'name', 'الساقط في الملف', 'reason', 'سورة غير معروفة'),
  jsonb_build_object('row', 13, 'name', 'أحمد غير المسجل', 'reason', 'لم يُربط'),
  jsonb_build_object('row', 14, 'student_id', 'ca000000-0000-0000-0000-000000000016', 'name', 'من حلقة أخرى', 'reason', 'لم يُربط'))) ->> 'unsaved')::int, 3, 'الحفظ يقبل ما لم يُحفظ معه');
select is(pg_temp.names(), 'طالب ساقط|أحمد غير المسجل|من حلقة أخرى', 'والقائمة في التقرير: المربوط باسمه الحالي وغيره باسمه في الملف، ولا يُكشف اسم طالب حلقة أخرى');
select is(public.monthly_report_unsaved(pg_temp.rep()) -> 'rows' -> 0 ->> 'reason', 'سورة غير معروفة', 'بالسبب');
select is((public.monthly_report_unsaved(pg_temp.rep()) ->> 'can_dismiss')::boolean, true, 'والمعلم يزيل ما عولج');
reset role;
select is((select sheet_unsaved -> 0 ->> 'name' from public.monthly_reports where id = pg_temp.rep()), null, 'المربوط بلا اسم مخزَّن');

select pg_temp.login('ca000000-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok($$select pg_temp.up('b', 'ملف2.xlsx', jsonb_build_array(pg_temp.row_(11, '15', 'الساقط في الملف')), null)$$, 'رفع لاحق بالطالب الساقط بلا p_unsaved');
select is(pg_temp.names(), 'أحمد غير المسجل|من حلقة أخرى', 'يختفي من دخل ويبقى غيره');
select lives_ok($$select pg_temp.up('c', 'ملف3.xlsx', jsonb_build_array(pg_temp.row_(11, '14', 'احمد غير المسجل')), null)$$, 'رفع باسم الملف نفسه بعد ربطه بطالب');
select is(pg_temp.names(), 'من حلقة أخرى', 'يختفي بالاسم ولو اختلفت الهمزة');
select lives_ok($$select pg_temp.up('d', 'ملف1.xlsx', jsonb_build_array(pg_temp.row_(11, '14', 'طالب محفوظ')), jsonb_build_array(jsonb_build_object('row', 15, 'name', 'اسم مصحَّح', 'reason', 'لم يُربط')))$$, 'إعادة رفع الملف الأول بعد تصحيحه');
select is(pg_temp.names(), 'اسم مصحَّح', 'تحل قائمته محل قائمته السابقة');
select throws_ok($$select pg_temp.up('e', 'x', jsonb_build_array(pg_temp.row_(11, '14', 'أ')), '{}'::jsonb)$$, 'P0001', 'validation_failed', 'القائمة مصفوفة');
reset role;

select pg_temp.login('ca000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$select public.monthly_report_unsaved(pg_temp.rep())$$, 'P0001', 'forbidden', 'معلم حلقة أخرى لا يقرأ القائمة');
select throws_ok($$select public.dismiss_sheet_unsaved(pg_temp.rep(), gen_random_uuid())$$, 'P0001', 'forbidden', 'ولا يزيل منها');
reset role;

select pg_temp.login('ca000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.dismiss_sheet_unsaved(pg_temp.rep(), gen_random_uuid())$$, 'P0001', 'not_found', 'صف غير موجود');
reset role;
update public.monthly_reports set status = 'approved', approved_at = now() where id = pg_temp.rep();
select pg_temp.login('ca000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.dismiss_sheet_unsaved(pg_temp.rep(), (public.monthly_report_unsaved(pg_temp.rep()) -> 'rows' -> 0 ->> 'id')::uuid)$$, 'P0001', 'invalid_state', 'المعتمد لا يُمس');
reset role;
update public.monthly_reports set status = 'draft', approved_at = null where id = pg_temp.rep();
select pg_temp.login('ca000000-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok($$select public.dismiss_sheet_unsaved(pg_temp.rep(), (public.monthly_report_unsaved(pg_temp.rep()) -> 'rows' -> 0 ->> 'id')::uuid)$$, 'المعلم يزيل ما عولج');
select is(pg_temp.names(), null, 'فتفرغ القائمة');
reset role;
select is((select count(*)::int from audit.audit_log where action = 'sheet_unsaved_dismissed' and entity_id = pg_temp.rep()::text), 1, 'والإزالة في السجل');
select * from finish();
rollback;
