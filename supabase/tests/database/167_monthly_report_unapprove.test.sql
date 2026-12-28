-- D295: إلغاء اعتماد التقرير الشهري، ومنع الاعتماد قبل نهاية الشهر، وتحديث الأرقام (AC-MR-1 إلى AC-MR-4)
begin;
select plan(24);
create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;
create function pg_temp.m0() returns date language sql as $$ select (date_trunc('month', current_date) - interval '1 month')::date $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم الحلقة', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'التأهيلية', 'course'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة ثانية', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 400, '16:00', '18:00' from generate_series(1, 7) d;
-- ثلاثة أيام حضور في الشهر الماضي (اقتراح عدد اللقاءات = 3)
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', pg_temp.m0() + n, 'present', 'a0000000-0000-0000-0000-000000000003'
  from generate_series(0, 2) n;
create function pg_temp.rid(p date) returns uuid language sql security definer as $$
  select id from public.monthly_reports where circle_id = 'c1000000-0000-0000-0000-00000000000a' and period = p $$;
create function pg_temp.ver(p uuid) returns int language sql security definer as $$ select version from public.monthly_reports where id = p $$;
create function pg_temp.days() returns int language sql security definer as $$
  select attendance_days from public.monthly_report_rows where report_id = pg_temp.rid(pg_temp.m0()) $$;
create function pg_temp.attend(n int) returns void language sql security definer as $$
  insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', pg_temp.m0() + n, 'present', 'a0000000-0000-0000-0000-000000000003') $$;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.build_monthly_report('c1000000-0000-0000-0000-00000000000a', pg_temp.m0()) ->> 'month_ended')::boolean, true, 'الشهر الماضي انتهى');
select is((public.build_monthly_report('c1000000-0000-0000-0000-00000000000a', current_date) ->> 'month_ended')::boolean, false, 'الشهر الحالي لم ينته');
select lives_ok($$ select public.set_monthly_report_note(pg_temp.rid(pg_temp.m0()), '51000000-0000-0000-0000-000000000001', 'ملاحظة المعلم') $$, 'ملاحظة على المسودة');
select ok(pg_temp.err($$ select public.approve_monthly_report(pg_temp.rid(pg_temp.m0()), pg_temp.ver(pg_temp.rid(pg_temp.m0()))) $$) like '%forbidden%', 'المعلم لا يعتمد');

reset role;
-- صف بلا تسجيل في الشهر (من ملف قديم): الاعتماد وإلغاؤه لا يحذفانه
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date);
insert into public.monthly_report_rows (report_id, student_id, sheet_attendance) values (pg_temp.rid(pg_temp.m0()), '51000000-0000-0000-0000-000000000002', 9);
create or replace function pg_temp.days() returns int language sql security definer as $$
  select attendance_days from public.monthly_report_rows where report_id = pg_temp.rid(pg_temp.m0()) and student_id = '51000000-0000-0000-0000-000000000001' $$;
select pg_temp.attend(3);

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$ select public.approve_monthly_report(pg_temp.rid(date_trunc('month', current_date)::date), pg_temp.ver(pg_temp.rid(date_trunc('month', current_date)::date))) $$, 'P0001', 'invalid_state', 'لا اعتماد قبل نهاية الشهر');
select throws_ok($$ select public.unapprove_monthly_report(pg_temp.rid(pg_temp.m0()), 'سبب مكتوب', pg_temp.ver(pg_temp.rid(pg_temp.m0()))) $$, 'P0001', 'invalid_state', 'المسودة لا يُلغى اعتمادها');
select is(public.approve_monthly_report(pg_temp.rid(pg_temp.m0()), pg_temp.ver(pg_temp.rid(pg_temp.m0()))) -> 'report' ->> 'status', 'approved', 'اعتُمد تقرير الشهر المنتهي');
select is(pg_temp.days(), 4, 'الاعتماد يضم ما سُجّل بعد إعداد المسودة');

reset role;
select pg_temp.attend(4);
select is(pg_temp.days(), 4, 'التسجيل بعد الاعتماد لا يغيّر المعتمد');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$ select public.unapprove_monthly_report(pg_temp.rid(pg_temp.m0()), 'سبب مكتوب', pg_temp.ver(pg_temp.rid(pg_temp.m0()))) $$, 'P0001', 'forbidden', 'المعلم لا يلغي الاعتماد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select throws_ok($$ select public.unapprove_monthly_report(pg_temp.rid(pg_temp.m0()), 'سبب مكتوب', pg_temp.ver(pg_temp.rid(pg_temp.m0()))) $$, 'P0001', 'forbidden', 'مشرف مركز آخر لا يلغي الاعتماد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$ select public.unapprove_monthly_report(pg_temp.rid(pg_temp.m0()), '  ', pg_temp.ver(pg_temp.rid(pg_temp.m0()))) $$, 'P0001', 'validation_failed', 'السبب إلزامي');
select throws_ok($$ select public.unapprove_monthly_report(pg_temp.rid(pg_temp.m0()), 'سبب مكتوب', 1) $$, 'P0001', 'stale_version', 'نسخة قديمة تُرفض');
create temp table u as select public.unapprove_monthly_report(pg_temp.rid(pg_temp.m0()), ' اعتُمد قبل نهاية الشهر ', pg_temp.ver(pg_temp.rid(pg_temp.m0()))) as j;
select is((select j -> 'report' ->> 'status' from u), 'draft', 'عاد مسودة');
select is((select j -> 'report' ->> 'approved_at' from u), null, 'أُزيل تاريخ الاعتماد');
select is((select j -> 'report' ->> 'reopen_reason' from u), 'اعتُمد قبل نهاية الشهر', 'حُفظ السبب');
select is((select j -> 'report' ->> 'reopened_by' from u), 'a0000000-0000-0000-0000-000000000002', 'وحُفظ من ألغاه');
select is(pg_temp.days(), 5, 'الأرقام من السجلات الآن');
reset role;
select is((select teacher_notes from public.monthly_report_rows where report_id = pg_temp.rid(pg_temp.m0()) and student_id = '51000000-0000-0000-0000-000000000001'), 'ملاحظة المعلم', 'الملاحظات باقية');
select is((select sheet_attendance from public.monthly_report_rows where report_id = pg_temp.rid(pg_temp.m0()) and student_id = '51000000-0000-0000-0000-000000000002'), 9, 'صف الملف القديم باقٍ');
select is((select activities from public.monthly_reports where id = pg_temp.rid(pg_temp.m0())), null, 'لقطة الفعاليات أُزيلت');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select lives_ok($$ select public.set_monthly_report_note(pg_temp.rid(pg_temp.m0()), '51000000-0000-0000-0000-000000000001', 'تعديل') $$, 'المعلم يعدّل بعد إلغاء الاعتماد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.approve_monthly_report(pg_temp.rid(pg_temp.m0()), pg_temp.ver(pg_temp.rid(pg_temp.m0()))) -> 'report' ->> 'status', 'approved', 'ويُعتمد من جديد');
reset role;
select ok(not has_function_privilege('anon', 'public.unapprove_monthly_report(uuid, text, int)', 'execute')
      and not has_function_privilege('authenticated', 'private.refresh_monthly_report_rows(uuid)', 'execute'), 'الصلاحيات على الدوال');
select * from finish();
rollback;
