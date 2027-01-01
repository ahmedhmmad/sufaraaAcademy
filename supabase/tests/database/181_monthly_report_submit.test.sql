-- spec/141: إرسال التقرير الشهري، وإعادته، ومتابعة الحلقات، والإعداد الآلي، والتذكير (AC-MR-5 إلى AC-MR-12)
begin;
select plan(57);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare d text;
begin execute p_sql; return 'no_error';
exception when others then get stacked diagnostics d = pg_exception_detail; return sqlerrm || ' ' || coalesce(d, ''); end $$;
create function pg_temp.m0() returns date language sql as $$ select (date_trunc('month', now() at time zone 'UTC') - interval '1 month')::date $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز بلا مشرف', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية', 'dir.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أول', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ثان', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مديرة الدورات', 'courses.head', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'معلم ب', 'teacher.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'academy_director'), ('a0000000-0000-0000-0000-000000000005', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000b', current_date - 400);
create function pg_temp.stu(p_center uuid) returns uuid language sql as $$ select id from public.students where home_center_id = p_center $$;
-- أ1 دورة لها حضور، أ2 تحفيظ له حضور، أ3 بلا تسجيلات، ب1 دورة في مركز بلا مشرف
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-0000000000a1', 'c0000000-0000-0000-0000-00000000000a', 'التأهيلية', 'course'),
  ('c1000000-0000-0000-0000-0000000000a2', 'c0000000-0000-0000-0000-00000000000a', 'النور', 'hifz'),
  ('c1000000-0000-0000-0000-0000000000a3', 'c0000000-0000-0000-0000-00000000000a', 'الهدى', 'course'),
  ('c1000000-0000-0000-0000-0000000000b1', 'c0000000-0000-0000-0000-00000000000b', 'المتقدمة', 'course');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-0000000000a1', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-0000000000a2', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-0000000000a3', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-0000000000b1', 'a0000000-0000-0000-0000-000000000006', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date)
  select pg_temp.stu(c.center_id), c.id, current_date - 400 from public.circles c where c.id::text like 'c1000000%';
insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
  select c.id, d, current_date - 400, '16:00', '18:00' from public.circles c, generate_series(1, 7) d where c.id::text like 'c1000000%';
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select pg_temp.stu(c.center_id), c.id, c.center_id, pg_temp.m0() + 2, 'present', 'a0000000-0000-0000-0000-000000000003'
    from public.circles c where c.id::text like 'c1000000%' and c.name <> 'الهدى';

create function pg_temp.rid(p text) returns uuid language sql security definer as $$
  select r.id from public.monthly_reports r join public.circles c on c.id = r.circle_id where c.name = p and r.period = pg_temp.m0() $$;
create function pg_temp.ver(p text) returns int language sql security definer as $$ select version from public.monthly_reports where id = pg_temp.rid(p) $$;
create function pg_temp.notes(p_user int, p_kind text) returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = ('a0000000-0000-0000-0000-00000000000' || p_user)::uuid and kind = p_kind $$;
create function pg_temp.state(p text) returns text language sql security invoker as $$
  select x ->> 'state' from jsonb_array_elements(public.monthly_report_status(pg_temp.m0())) x where x ->> 'circle' = p $$;
create function pg_temp.pend(p_kind text) returns int language sql security invoker as $$
  select count(*)::int from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = p_kind $$;

-- ------------------------------------------------ قبل أي تقرير: المتابعة على الحلقات
select pg_temp.login('a0000000-0000-0000-0000-000000000002'); set local role authenticated;
select is(pg_temp.state('النور'), 'none', 'حلقة لها تسجيلات بلا تقرير تظهر للمشرف');
select is(pg_temp.state('الهدى'), 'no_records', 'حلقة بلا تسجيلات تظهر بحالها');
select is(pg_temp.state('المتقدمة'), null, 'مشرف أ لا يرى مركزاً آخر');
reset role;

-- ------------------------------------------------ الإعداد الآلي
select is(private.monthly_report_tick(), 3, 'أُعدّ تقرير لكل حلقة لها تسجيلات');
select is(pg_temp.rid('الهدى'), null, 'لا تقرير لحلقة بلا تسجيلات');
select is(private.monthly_report_tick(), 0, 'الإعادة لا تكرر الإشعار');
select is(pg_temp.notes(3, 'monthly_report_ready'), 1, 'أُشعر المعلم بأن تقريره جاهز');
select is((select attendance_days from public.monthly_report_rows where report_id = pg_temp.rid('التأهيلية')), 1, 'الأرقام من السجلات');

select pg_temp.login('a0000000-0000-0000-0000-000000000002'); set local role authenticated;
select is(pg_temp.pend('monthly_report'), 0, 'المسودة لا تظهر عند المشرف قبل الإرسال');
reset role;

-- ------------------------------------------------ الإرسال
select pg_temp.login('a0000000-0000-0000-0000-000000000003'); set local role authenticated;
select is(pg_temp.pend('monthly_report_send'), 1, 'عند المعلم بند «أرسل التقرير»');
select is((public.get_monthly_report(pg_temp.rid('التأهيلية')) ->> 'can_submit')::boolean, true, 'للمعلم أن يرسل');
select ok(pg_temp.err(format('select public.submit_monthly_report(%L, 999)', pg_temp.rid('التأهيلية'))) like 'stale_version%', 'نسخة قديمة تُرفض');
select ok(pg_temp.err(format('select public.submit_monthly_report(%L, 1)', pg_temp.rid('النور'))) like 'forbidden%', 'لا يرسل تقرير غيره');
select ok((public.submit_monthly_report(pg_temp.rid('التأهيلية'), pg_temp.ver('التأهيلية')) -> 'report' ->> 'submitted_at') is not null, 'أُرسل');
select ok(pg_temp.err(format('select public.submit_monthly_report(%L, %s)', pg_temp.rid('التأهيلية'), pg_temp.ver('التأهيلية'))) like '%report_already_submitted%', 'لا يُرسل مرتين');
select is((public.get_monthly_report(pg_temp.rid('التأهيلية')) ->> 'can_edit')::boolean, false, 'لا يعدّله المعلم بعد الإرسال');
select ok(pg_temp.err(format($q$select public.set_monthly_report_note(%L, '51000000-0000-0000-0000-000000000001', 'x')$q$, pg_temp.rid('التأهيلية'))) like '%report_submitted%', 'والملاحظة مقفلة');
select ok(pg_temp.err(format($q$select public.set_monthly_report_summary(%L, 'x', 3, %s)$q$, pg_temp.rid('التأهيلية'), pg_temp.ver('التأهيلية'))) like '%report_submitted%', 'والملخص مقفل');
select ok(pg_temp.err(format($q$select public.build_monthly_report('c1000000-0000-0000-0000-0000000000a1', %L)$q$, pg_temp.m0())) like '%report_submitted%', 'وتحديث الأرقام مقفل');
select is(pg_temp.pend('monthly_report_send'), 0, 'وزال البند عن المعلم');
select lives_ok($$ select public.build_monthly_report('c1000000-0000-0000-0000-0000000000a1', current_date) $$, 'تقرير الشهر الجاري يُعدّ');
select ok(pg_temp.err(format('select public.submit_monthly_report(%L, 1)', (select r.id from public.monthly_reports r where r.period > pg_temp.m0() limit 1))) like '%report_submit_early%', 'ولا يُرسل قبل نهاية شهره');
reset role;
select is(pg_temp.notes(2, 'monthly_report_submitted'), 1, 'أُشعر المشرف');
select is(pg_temp.notes(1, 'monthly_report_submitted'), 0, 'ولا يُشعر المدير بكل تقرير');

-- ------------------------------------------------ الإعادة
select pg_temp.login('a0000000-0000-0000-0000-000000000002'); set local role authenticated;
select is(pg_temp.pend('monthly_report'), 1, 'المُرسَل عند المشرف');
select is(pg_temp.state('التأهيلية'), 'submitted', 'حاله «ينتظر الاعتماد»');
select lives_ok(format($q$select public.set_monthly_report_note(%L, '51000000-0000-0000-0000-000000000001', 'من المشرف')$q$, pg_temp.rid('التأهيلية')), 'المشرف يعدّل المُرسَل');
select ok(pg_temp.err(format($q$select public.return_monthly_report(%L, ' ', %s)$q$, pg_temp.rid('التأهيلية'), pg_temp.ver('التأهيلية'))) like 'validation_failed%', 'سبب الإعادة إلزامي');
select ok(pg_temp.err(format($q$select public.return_monthly_report(%L, 'ناقص', %s)$q$, pg_temp.rid('النور'), pg_temp.ver('النور'))) like '%report_not_submitted%', 'لا يُعاد ما لم يُرسل');
select is(public.return_monthly_report(pg_temp.rid('التأهيلية'), 'أكمل الملاحظات', pg_temp.ver('التأهيلية')) -> 'report' ->> 'return_reason', 'أكمل الملاحظات', 'أُعيد بسببه');
reset role;
select is((select body from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000003' and kind = 'monthly_report_returned') like '%أكمل الملاحظات%', true, 'وصل السبب إلى المعلم');
select pg_temp.login('a0000000-0000-0000-0000-000000000003'); set local role authenticated;
select ok(pg_temp.err(format($q$select public.return_monthly_report(%L, 'سبب', 1)$q$, pg_temp.rid('التأهيلية'))) like 'forbidden%', 'المعلم لا يعيد');
select ok((public.submit_monthly_report(pg_temp.rid('التأهيلية'), pg_temp.ver('التأهيلية')) -> 'report' ->> 'return_reason') is null, 'يرسله من جديد فيزول سبب الإعادة');
reset role;

-- ------------------------------------------------ الاعتماد واكتمال المركز
select pg_temp.login('a0000000-0000-0000-0000-000000000002'); set local role authenticated;
select is(public.approve_monthly_report(pg_temp.rid('التأهيلية'), pg_temp.ver('التأهيلية')) -> 'report' ->> 'status', 'approved', 'اعتُمد');
reset role;
select is(pg_temp.notes(3, 'monthly_report_approved'), 1, 'أُشعر المعلم بالاعتماد');
select is(pg_temp.notes(1, 'monthly_reports_complete'), 0, 'المركز لم يكتمل بعد');

-- ------------------------------------------------ التذكير
update public.profiles set phone = '+970599000001' where id = 'a0000000-0000-0000-0000-000000000004';
select pg_temp.login('a0000000-0000-0000-0000-000000000004'); set local role authenticated;
select ok(pg_temp.err($$ select public.remind_monthly_reports(pg_temp.m0(), array['c1000000-0000-0000-0000-0000000000a2']::uuid[], false) $$) like 'forbidden%', 'المعلم لا يذكّر');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002'); set local role authenticated;
select ok(pg_temp.err($$ select public.remind_monthly_reports(pg_temp.m0(), array['c1000000-0000-0000-0000-0000000000b1']::uuid[], false) $$) like 'forbidden%', 'ولا المشرف في مركز آخر');
create temp table t1 as select public.remind_monthly_reports(pg_temp.m0(), array['c1000000-0000-0000-0000-0000000000a1', 'c1000000-0000-0000-0000-0000000000a2']::uuid[], false) as j;
select is((select j ->> 'reminded' || '/' || (j ->> 'whatsapp') || '/' || (j ->> 'done') from t1), '1/0/1', 'ذُكّر من لم يرسل، لا من اعتُمد تقريره');
select is((public.remind_monthly_reports(pg_temp.m0(), array['c1000000-0000-0000-0000-0000000000a2']::uuid[], false) ->> 'recent')::int, 1, 'لا تذكير ثان في اليوم نفسه');
select is((public.remind_monthly_reports(pg_temp.m0(), array['c1000000-0000-0000-0000-0000000000a2']::uuid[], true) ->> 'whatsapp')::int, 1, 'والواتساب بعد تذكير النظام جائز');
select is((public.remind_monthly_reports(pg_temp.m0(), array['c1000000-0000-0000-0000-0000000000a2']::uuid[], true) ->> 'recent')::int, 1, 'ولا يتكرر الواتساب');
select ok((select x ->> 'reminded_at' from jsonb_array_elements(public.monthly_report_status(pg_temp.m0())) x where x ->> 'circle' = 'النور') is not null, 'ويظهر وقت التذكير');
reset role;
select is((select count(*)::int from public.staff_wa_queue where kind = 'monthly_report_reminder' and status = 'pending'), 1, 'رسالة واحدة في صف الواتساب');
select is((select private.staff_wa_stale(q) from public.staff_wa_queue q where kind = 'monthly_report_reminder'), false, 'تُرسل ما دام لم يُرسل');
select ok((private.staff_wa_claim('b1') -> 0 -> 'items' -> 0 ->> 'title') like '%النور%لم يُرسل بعد%', 'ونصها يسمّي الحلقة');

-- المعلم الثاني يرسل فيعتمد المشرف: اكتمل المركز رغم حلقة بلا تسجيلات
select pg_temp.login('a0000000-0000-0000-0000-000000000004'); set local role authenticated;
select lives_ok(format('select public.submit_monthly_report(%L, %s)', pg_temp.rid('النور'), pg_temp.ver('النور')), 'أرسل الثاني');
reset role;
select is((select private.staff_wa_stale(q) from public.staff_wa_queue q where kind = 'monthly_report_reminder'), true, 'بعد الإرسال لا تصله رسالة التذكير');
select pg_temp.login('a0000000-0000-0000-0000-000000000002'); set local role authenticated;
select lives_ok(format('select public.approve_monthly_report(%L, %s)', pg_temp.rid('النور'), pg_temp.ver('النور')), 'واعتُمد');
select lives_ok(format($q$select public.unapprove_monthly_report(%L, 'خطأ في الأرقام', %s)$q$, pg_temp.rid('النور'), pg_temp.ver('النور')), 'ثم أُلغي اعتماده');
select is(pg_temp.state('النور'), 'returned', 'فيعود إلى المعلم');
select lives_ok(format('select public.approve_monthly_report(%L, %s)', pg_temp.rid('النور'), pg_temp.ver('النور')), 'وللمشرف اعتماده دون إرسال');
reset role;
select is((select string_agg(title || ' | ' || body, ',') from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000001' and kind = 'monthly_reports_complete'),
  'اكتملت تقارير ' || private.month_ar(pg_temp.m0()) || ' في مركز أ | حلقات التحفيظ: 1 · الدورات: 1', 'إشعار واحد للمدير باكتمال المركز');

-- ------------------------------------------------ مركز بلا مشرف: مدير القسم
select pg_temp.login('a0000000-0000-0000-0000-000000000006'); set local role authenticated;
select lives_ok(format('select public.submit_monthly_report(%L, %s)', pg_temp.rid('المتقدمة'), pg_temp.ver('المتقدمة')), 'أرسل معلم المركز الآخر');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005'); set local role authenticated;
select is(pg_temp.pend('monthly_report'), 1, 'يصل إلى مديرة الدورات');
select is((select count(*)::int from public.monthly_report_rows where report_id = pg_temp.rid('المتقدمة')) || '/' || (select count(*)::int from public.monthly_reports where id = pg_temp.rid('النور')), '1/0', 'تقرأ تقارير الدورات لا التحفيظ');
select is(public.approve_monthly_report(pg_temp.rid('المتقدمة'), pg_temp.ver('المتقدمة')) -> 'report' ->> 'status', 'approved', 'وتعتمده');
reset role;
select * from finish();
rollback;
