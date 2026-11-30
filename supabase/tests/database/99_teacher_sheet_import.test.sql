-- D225 م-2: حفظ تقرير شهر المعلم المرفوع كما هو (import_teacher_month_sheet وteacher_sheet_context)
begin;
select plan(30);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b7000000-0000-0000-0000-000000000001', 'مركز الرفع', 'TSU', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('b7000000-0000-0000-0000-000000000002', 'معلم الحلقة', 'test.tsu.teacher', 'staff'),
  ('b7000000-0000-0000-0000-000000000003', 'معلم آخر', 'test.tsu.other', 'staff'),
  ('b7000000-0000-0000-0000-000000000004', 'طالب أول', 'test.tsu.a', 'student'),
  ('b7000000-0000-0000-0000-000000000005', 'طالب برصد يومي', 'test.tsu.b', 'student'),
  ('b7000000-0000-0000-0000-000000000006', 'طالب بعمل لاحق', 'test.tsu.d', 'student'),
  ('b7000000-0000-0000-0000-000000000007', 'طالب خارج الحلقة', 'test.tsu.x', 'student');
insert into public.students (id, profile_id, home_center_id) values
  ('b7000000-0000-0000-0000-000000000014', 'b7000000-0000-0000-0000-000000000004', 'b7000000-0000-0000-0000-000000000001'),
  ('b7000000-0000-0000-0000-000000000015', 'b7000000-0000-0000-0000-000000000005', 'b7000000-0000-0000-0000-000000000001'),
  ('b7000000-0000-0000-0000-000000000016', 'b7000000-0000-0000-0000-000000000006', 'b7000000-0000-0000-0000-000000000001'),
  ('b7000000-0000-0000-0000-000000000017', 'b7000000-0000-0000-0000-000000000007', 'b7000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, programs) values
  ('b7000000-0000-0000-0000-000000000021', 'b7000000-0000-0000-0000-000000000001', 'حلقة الرفع', 'hifz', '{hifz,tathbeet,arabic_reading}'),
  ('b7000000-0000-0000-0000-000000000022', 'b7000000-0000-0000-0000-000000000001', 'حلقة أخرى', 'hifz', '{hifz}');
insert into public.center_memberships (user_id, center_id, role) values
  ('b7000000-0000-0000-0000-000000000002', 'b7000000-0000-0000-0000-000000000001', 'teacher'),
  ('b7000000-0000-0000-0000-000000000003', 'b7000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('b7000000-0000-0000-0000-000000000021', 'b7000000-0000-0000-0000-000000000002', 'main', '2026-09-01'),
  ('b7000000-0000-0000-0000-000000000022', 'b7000000-0000-0000-0000-000000000003', 'main', '2026-09-01');
insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('b7000000-0000-0000-0000-000000000014', 'b7000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('b7000000-0000-0000-0000-000000000015', 'b7000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('b7000000-0000-0000-0000-000000000016', 'b7000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz'),
  ('b7000000-0000-0000-0000-000000000017', 'b7000000-0000-0000-0000-000000000022', '2026-09-01', 'hifz');
-- رصد يومي للطالب الثاني في أكتوبر (ربع صفحة × 4 = صفحة)، وعمل لاحق في نوفمبر للطالب الثالث
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, start_idx, end_idx) values
  ('b7000000-0000-0000-0000-000000000015', 'b7000000-0000-0000-0000-000000000021', 'b7000000-0000-0000-0000-000000000001',
   'b7000000-0000-0000-0000-000000000002', 'b7000000-0000-0000-0000-000000000002', '2026-10-10', 'new_memorization', 4, 1, 5),
  ('b7000000-0000-0000-0000-000000000016', 'b7000000-0000-0000-0000-000000000021', 'b7000000-0000-0000-0000-000000000001',
   'b7000000-0000-0000-0000-000000000002', 'b7000000-0000-0000-0000-000000000002', '2026-11-05', 'new_memorization', 4, 5000, 5010);

create temp table rows_a as select jsonb_build_array(jsonb_build_object(
  'row', 11, 'student_id', 'b7000000-0000-0000-0000-000000000014', 'program', 'hifz',
  'new', jsonb_build_object('start_idx', 6230, 'end_idx', 6200, 'quarters', 8), 'review_quarters', 4,
  'direction', 'desc', 'memorized_juz', 1, 'attendance', 18, 'plan_quarters', 60, 'notes', 'بدأ في 9-10')) as v;
create temp table sha as select repeat('a', 64) as a, repeat('b', 64) as b;
grant select on rows_a, sha to authenticated;

-- ---------------------------------------------------------------- السياق
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(jsonb_array_length((select v -> 'students' from (select public.teacher_sheet_context('b7000000-0000-0000-0000-000000000021', '2026-10-01') as v) ctx)), 3, 'السياق: طلاب الحلقة في الشهر');
select is((select (x ->> 'has_daily')::boolean from (select public.teacher_sheet_context('b7000000-0000-0000-0000-000000000021', '2026-10-01') as v) ctx, jsonb_array_elements(ctx.v -> 'students') x where x ->> 'name' = 'طالب برصد يومي'), true, 'ومن له رصد يومي');
select is((select (x ->> 'has_daily')::boolean from (select public.teacher_sheet_context('b7000000-0000-0000-0000-000000000021', '2026-10-01') as v) ctx, jsonb_array_elements(ctx.v -> 'students') x where x ->> 'name' = 'طالب أول'), false, 'ومن لا رصد له');
select is(jsonb_array_length(public.teacher_sheet_circles()), 1, 'الرفع الجماعي: المعلم يرى حلقته وحدها');
select is(public.teacher_sheet_circles() -> 0 -> 'teachers', '["معلم الحلقة"]'::jsonb, 'بمعلميها');
select is((select (v ->> 'can_change_program')::boolean from (select public.teacher_sheet_context('b7000000-0000-0000-0000-000000000021', '2026-10-01') as v) ctx), false, 'المعلم لا يغيّر البرنامج');

-- ---------------------------------------------------------------- الحفظ
select is((public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', (select a from sha), 'تقرير.xlsx',
          'بعد العصر', (select v from rows_a)) ->> 'applied')::int, 1, 'المعلم يرفع تقرير حلقته');
reset role;
select is((select count(*)::int from public.student_work where student_id = 'b7000000-0000-0000-0000-000000000014' and voided_at is null and import_job_id is not null), 2,
  'عمل حفظ وعمل مراجعة بسجل الرفع');
select is((select work_date from public.student_work where student_id = 'b7000000-0000-0000-0000-000000000014' and kind = 'new_memorization' and voided_at is null), '2026-10-31'::date,
  'بتاريخ آخر الشهر');
select is(private.student_last_idx('b7000000-0000-0000-0000-000000000014'), 6200, 'الموضع من نهاية النطاق');
select is((select direction from public.student_progress where student_id = 'b7000000-0000-0000-0000-000000000014'), 'desc', 'والاتجاه من الملف (لم يكن مضبوطاً)');
select is((select memorized_juz::int from public.student_details where student_id = 'b7000000-0000-0000-0000-000000000014'), 1, 'والأجزاء المحفوظة');
select is((select quarters::int from public.student_month_plans where student_id = 'b7000000-0000-0000-0000-000000000014' and month = '2026-11-01'), 60, 'وخطة الشهر التالي');
select is((select rr.sheet_attendance from public.monthly_report_rows rr join public.monthly_reports r on r.id = rr.report_id
           where r.circle_id = 'b7000000-0000-0000-0000-000000000021' and r.period = '2026-10-01' and rr.student_id = 'b7000000-0000-0000-0000-000000000014'), 18,
  'وأيام الحضور في سطر التقرير');
select is((select memorization_time from public.monthly_reports where circle_id = 'b7000000-0000-0000-0000-000000000021' and period = '2026-10-01'), 'بعد العصر', 'ووقت التحفيظ');

-- إعادة رفع الملف نفسه: لا تكرار
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', (select a from sha), 'تقرير.xlsx', null, (select v from rows_a));
reset role;
select is((select count(*)::int from public.student_work where student_id = 'b7000000-0000-0000-0000-000000000014' and voided_at is null), 2, 'إعادة الرفع لا تكرر الأعمال');
select is((select count(*)::int from public.import_jobs where kind = 'teacher_sheet' and target_id = 'b7000000-0000-0000-0000-000000000021' and status = 'applied'), 1,
  'وسجل الرفع السابق للملف نفسه يُلغى');

-- ---------------------------------------------------------------- الرصد اليومي
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', (select b from sha), null, null,
  jsonb_build_array(jsonb_build_object('row', 12, 'student_id', 'b7000000-0000-0000-0000-000000000015', 'new', jsonb_build_object('start_idx', 1, 'end_idx', 20, 'quarters', 12))))$$,
  'P0001', 'invalid_state', 'طالب له رصد يومي: لا يُكتب له بلا اختيار');
select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', (select b from sha), null, null,
  jsonb_build_array(jsonb_build_object('row', 12, 'student_id', 'b7000000-0000-0000-0000-000000000015', 'mode', 'file_total',
                                       'new', jsonb_build_object('start_idx', 1, 'end_idx', 20, 'quarters', 12))));
reset role;
select is((select sum(quarters)::int from public.student_work where student_id = 'b7000000-0000-0000-0000-000000000015' and kind = 'new_memorization' and voided_at is null), 12,
  'باختيار «الملف إجمالياً» يُضاف الفرق فقط (الشهر = ما في الملف)');
select is((select count(*)::int from public.student_work where student_id = 'b7000000-0000-0000-0000-000000000015' and import_job_id is null and voided_at is null), 1,
  'والرصد اليومي باقٍ');

-- عمل لاحق: الموضع لا يُكتب فوقه
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', repeat('c', 64), null, null,
  jsonb_build_array(jsonb_build_object('row', 13, 'student_id', 'b7000000-0000-0000-0000-000000000016', 'new', jsonb_build_object('start_idx', 4000, 'end_idx', 4100, 'quarters', 20))));
reset role;
select is(private.student_last_idx('b7000000-0000-0000-0000-000000000016'), 5010, 'عمل بعد آخر الشهر: يبقى موضعه');

-- ---------------------------------------------------------------- الرفض
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', repeat('d', 64), null, null,
  jsonb_build_array(jsonb_build_object('row', 11, 'student_id', 'b7000000-0000-0000-0000-000000000014', 'program', 'tathbeet',
                                       'tathbeet', jsonb_build_object('quarters', 8))))$$,
  'P0001', 'forbidden', 'تغيير البرنامج يحتاج enrollments.manage');
select throws_ok($$select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', repeat('d', 64), null, null,
  jsonb_build_array(jsonb_build_object('row', 11, 'student_id', 'b7000000-0000-0000-0000-000000000014', 'reading', jsonb_build_object('from', 1, 'to', 5))))$$,
  'P0001', 'invalid_state', 'نوع العمل يطابق برنامج الطالب');
select throws_ok($$select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', repeat('d', 64), null, null,
  jsonb_build_array(jsonb_build_object('row', 11, 'student_id', 'b7000000-0000-0000-0000-000000000017', 'review_quarters', 4)))$$,
  'P0001', 'invalid_state', 'طالب ليس في الحلقة');
reset role;

select pg_temp.login('b7000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$select public.teacher_sheet_context('b7000000-0000-0000-0000-000000000021', '2026-10-01')$$, 'P0001', 'forbidden', 'معلم حلقة أخرى لا يرى السياق');
select throws_ok($$select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', repeat('e', 64), null, null, (select v from rows_a))$$,
  'P0001', 'forbidden', 'ولا يرفع لها');
reset role;

-- ---------------------------------------------------------------- حد طلبات الذكاء الاصطناعي (م-3)
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.teacher_sheet_ai_consume('b7000000-0000-0000-0000-000000000021', 3)$$, 'P0001', 'invalid_state', 'الذكاء الاصطناعي موقوف: لا طلب');
reset role;
update private.ai_settings set key_enc = 'v1:aXY:dGFn:Y3Q', key_last4 = 'x9Z1', enabled = true, monthly_limit = 1 where id;
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.teacher_sheet_ai_consume('b7000000-0000-0000-0000-000000000021', 3) ->> 'used')::int, 1, 'طلب واحد يُحتسب للدفعة');
select throws_ok($$select public.teacher_sheet_ai_consume('b7000000-0000-0000-0000-000000000021', 3)$$, 'P0001', 'invalid_state', 'والحد الشهري يوقف ما بعده');
reset role;

update public.monthly_reports set status = 'approved', approved_at = now() where circle_id = 'b7000000-0000-0000-0000-000000000021' and period = '2026-10-01';
select pg_temp.login('b7000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.import_teacher_month_sheet('b7000000-0000-0000-0000-000000000021', '2026-10-01', repeat('f', 64), null, null, (select v from rows_a))$$,
  'P0001', 'invalid_state', 'التقرير المعتمد لا يُمس');
reset role;

select * from finish();
rollback;
