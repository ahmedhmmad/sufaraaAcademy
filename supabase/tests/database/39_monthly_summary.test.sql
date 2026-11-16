-- D108: «الدروس المنجزة» و«عدد اللقاءات» في التقرير الشهري: الكتابة للمعلم صاحب الحلقة، الرفض لغيره وبعد الاعتماد،
-- الحدود، اقتراح عدد اللقاءات، ظهورهما في التصدير، والاستيراد (مدير المركز فقط، والمعتمَد يُرفض، وإعادة الرفع آمنة).
begin;
select plan(20);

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

-- ======================= المعلم: بناء التقرير وكتابة الملخص =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table r1 as select public.build_monthly_report('c1000000-0000-0000-0000-00000000000a', pg_temp.m0()) as j;
select is((select j ->> 'suggested_meetings' from r1), '3', 'الاقتراح: عدد الأيام المختلفة المسجَّل فيها حضور');
select is((select j -> 'report' ->> 'lessons_done' from r1), null, 'الحقلان فارغان في البداية');
create temp table r2 as select public.set_monthly_report_summary((select (j -> 'report' ->> 'id')::uuid from r1), 'الدروس من 1 إلى 5', 3, (select (j -> 'report' ->> 'version')::int from r1)) as j;
select is((select j -> 'report' ->> 'lessons_done' from r2), 'الدروس من 1 إلى 5', 'حُفظت الدروس المنجزة');
select is((select (j -> 'report' ->> 'meetings_count')::int from r2), 3, 'حُفظ عدد اللقاءات');
select ok(pg_temp.err(format('select public.set_monthly_report_summary(%L, ''x'', 3, 1)', (select j -> 'report' ->> 'id' from r1))) like '%stale_version%', 'نسخة قديمة تُرفض');
select ok(pg_temp.err(format('select public.set_monthly_report_summary(%L, ''x'', 32, null)', (select j -> 'report' ->> 'id' from r1))) like '%validation_failed%', 'عدد لقاءات فوق 31 يُرفض');
select ok(pg_temp.err(format('select public.set_monthly_report_summary(%L, ''x'', -1, null)', (select j -> 'report' ->> 'id' from r1))) like '%validation_failed%', 'عدد لقاءات سالب يُرفض');
select ok(pg_temp.err(format('select public.set_monthly_report_summary(%L, %L, 3, null)', (select j -> 'report' ->> 'id' from r1), repeat('ب', 1001))) like '%validation_failed%', 'نص أطول من 1000 يُرفض');
select is((public.get_monthly_report((select (j -> 'report' ->> 'id')::uuid from r1)) -> 'report' ->> 'meetings_count')::int, 3, 'يظهر في get_monthly_report');
-- التصدير يحمل الحقلين والاقتراح
create temp table x1 as select public.get_circle_month_export('c1000000-0000-0000-0000-00000000000a', pg_temp.m0()) as j;
select is((select j -> 'report' ->> 'lessons_done' from x1), 'الدروس من 1 إلى 5', 'التصدير يحمل الدروس');
select is((select (j -> 'report' ->> 'meetings_count')::int from x1), 3, 'التصدير يحمل عدد اللقاءات');
select is((select j ->> 'suggested_meetings' from x1), '3', 'التصدير يحمل الاقتراح');

-- ======================= الرفض لغير صاحب الحلقة =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select ok(pg_temp.err(format('select public.set_monthly_report_summary(%L, ''x'', 1, null)', (select j -> 'report' ->> 'id' from r1))) like '%forbidden%', 'معلم حلقة أخرى مرفوض');

-- ======================= الاستيراد =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select ok(pg_temp.err('select public.import_monthly_summary(''c0000000-0000-0000-0000-00000000000a'', ''[{"row":2,"circle":"التأهيلية","period":"2026-01-01","lessons_done":"x","meetings_count":4}]''::jsonb, true)') like '%forbidden%', 'المعلم لا يستورد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select ok(pg_temp.err('select public.import_monthly_summary(''c0000000-0000-0000-0000-00000000000a'', ''[{"row":2,"circle":"التأهيلية","period":"2026-01-01","lessons_done":"x","meetings_count":4}]''::jsonb, true)') like '%forbidden%', 'مشرف مركز آخر مرفوض');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
create temp table i1 as select public.import_monthly_summary('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"التأهيلية","period":"2026-01-01","lessons_done":"الدرس الأول","meetings_count":4},
    {"row":3,"circle":"غير موجودة","period":"2026-01-01","lessons_done":"x","meetings_count":4},
    {"row":4,"circle":"التأهيلية","period":"2026-01-15","lessons_done":"مكرر","meetings_count":2},
    {"row":5,"circle":"حلقة ثانية","period":"2026-01-01","lessons_done":null,"meetings_count":40}]'::jsonb, true) as j;
select is((select jsonb_array_length(j -> 'errors') from i1), 3, 'ثلاثة أخطاء: حلقة مجهولة، وتكرار، وقيمة خارج الحد');
select is((select j -> 'errors' -> 0 ->> 'reason' from i1), 'circle_not_found', 'سبب الخطأ الأول');

create temp table i2 as select public.import_monthly_summary('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"التأهيلية","period":"2026-01-01","lessons_done":"الدرس الأول","meetings_count":4}]'::jsonb, false) as j;
select is((select (j ->> 'applied')::boolean from i2), true, 'طُبِّق الاستيراد');
reset role;
select is((select meetings_count from public.monthly_reports where circle_id = 'c1000000-0000-0000-0000-00000000000a' and period = '2026-01-01'), 4, 'أُنشئت مسودة وكُتب العدد');

-- المعتمَد يُرفض
update public.monthly_reports set status = 'approved', approved_at = now() where circle_id = 'c1000000-0000-0000-0000-00000000000a' and period = '2026-01-01';
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((select j -> 'errors' -> 0 ->> 'reason' from (select public.import_monthly_summary('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"التأهيلية","period":"2026-01-01","lessons_done":"تعديل","meetings_count":5}]'::jsonb, true) as j) q), 'report_approved', 'تقرير معتمد لا يُستورد فوقه');

select * from finish();
rollback;
