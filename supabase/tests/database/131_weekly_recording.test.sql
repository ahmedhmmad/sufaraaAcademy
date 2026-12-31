-- spec/101: الرصد الأسبوعي للحلقة أو الدورة
begin;
select plan(27);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('ba000000-0000-0000-0000-000000000001', 'مركز الأسبوعي', 'WKL', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('ba000000-0000-0000-0000-000000000002', 'معلم الأسبوعي', 'test.wkl.teacher', 'staff'),
  ('ba000000-0000-0000-0000-000000000004', 'طالب أسبوعي', 'test.wkl.a', 'student'),
  ('ba000000-0000-0000-0000-000000000005', 'مدير الأسبوعي', 'test.wkl.admin', 'staff');
insert into public.user_global_roles (user_id, role) values ('ba000000-0000-0000-0000-000000000005', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('ba000000-0000-0000-0000-000000000014', 'ba000000-0000-0000-0000-000000000004', 'ba000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, programs) values
  ('ba000000-0000-0000-0000-000000000021', 'ba000000-0000-0000-0000-000000000001', 'حلقة أسبوعية', 'hifz', '{hifz}');
insert into public.center_memberships (user_id, center_id, role) values
  ('ba000000-0000-0000-0000-000000000002', 'ba000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('ba000000-0000-0000-0000-000000000021', 'ba000000-0000-0000-0000-000000000002', 'main', current_date - 60);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('ba000000-0000-0000-0000-000000000014', 'ba000000-0000-0000-0000-000000000021', current_date - 60);
-- ثلاثة أيام في الأسبوع
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
select 'ba000000-0000-0000-0000-000000000021', d, current_date - 60 from unnest(array[1, 3, 5]::smallint[]) d;

create function pg_temp.items(p int, a int) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('student_id', 'ba000000-0000-0000-0000-000000000014', 'days_present', p, 'days_absent', a))
$$;

-- ---------------------------------------------------------------- الصلاحية
select ok(exists (select 1 from public.role_permissions where role = 'admin' and permission = 'circles.recording_mode'),
  'circles.recording_mode للمدير');
select ok(not exists (select 1 from public.role_permissions where role = 'teacher' and permission = 'circles.recording_mode'),
  'والمعلم لا يغيّر وضع الرصد');
select is((select recording_mode from public.circles where id = 'ba000000-0000-0000-0000-000000000021'), 'daily', 'الافتراضي يومي');

set local role authenticated;
select pg_temp.login('ba000000-0000-0000-0000-000000000002');
select throws_ok($$ select public.set_circle_recording_mode('ba000000-0000-0000-0000-000000000021', 'weekly') $$,
  null, null, 'المعلم لا يحوّل الحلقة إلى أسبوعي');
select throws_ok($$ select public.record_weekly_attendance('ba000000-0000-0000-0000-000000000021', pg_temp.items(3, 0)) $$,
  'invalid_state', 'لا تسجيل أسبوعي لحلقة يومية');

select pg_temp.login('ba000000-0000-0000-0000-000000000005');
select is(public.set_circle_recording_mode('ba000000-0000-0000-0000-000000000021', 'weekly') ->> 'recording_mode', 'weekly',
  'المدير يحوّلها إلى أسبوعي');
select throws_like($$ select public.set_circle_recording_mode('ba000000-0000-0000-0000-000000000021', 'monthly') $$,
  '%validation_failed%', 'وضع غير معروف يُرفض');

-- ---------------------------------------------------------------- تسجيل المعلم
select pg_temp.login('ba000000-0000-0000-0000-000000000002');
select is((public.circle_week_status('ba000000-0000-0000-0000-000000000021') ->> 'due')::boolean, true, 'أول أسبوع مستحق فوراً');
select throws_like($$ select public.record_weekly_attendance('ba000000-0000-0000-0000-000000000021', pg_temp.items(3, 1)) $$,
  '%validation_failed%', 'الحضور والغياب لا يتجاوزان أيام الحلقة في الأسبوع');
select is(public.record_weekly_attendance('ba000000-0000-0000-0000-000000000021', pg_temp.items(2, 1),
          null, 'ba000000-0000-0000-0000-0000000000f1') -> 'items' -> 0 ->> 'days_present', '2', 'المعلم يسجّل حضور الأسبوع');
select is((public.record_weekly_attendance('ba000000-0000-0000-0000-000000000021', pg_temp.items(2, 1),
          null, 'ba000000-0000-0000-0000-0000000000f1') ->> 'duplicate')::boolean, true, 'إعادة رفع العملية نفسها لا تكرّر');
select is(public.record_weekly_attendance('ba000000-0000-0000-0000-000000000021', pg_temp.items(3, 0)) -> 'items' -> 0 ->> 'days_present',
  '3', 'ويعدّل الأسبوع نفسه قبل موعد التالي');
select is((public.circle_week_status('ba000000-0000-0000-0000-000000000021') ->> 'due')::boolean, false, 'وبعده لا يُستحق قبل 7 أيام');
select is((public.circle_week_status('ba000000-0000-0000-0000-000000000021') ->> 'next_due')::date, current_date + 7, 'الموعد التالي بعد أسبوع');

-- أسبوع سابق مسجَّل قبل 3 أيام: الجديد اليوم مبكر
reset role;
update public.weekly_attendance set week_end = current_date - 3, week_start = current_date - 9
  where circle_id = 'ba000000-0000-0000-0000-000000000021';
set local role authenticated;
select throws_ok($$ select public.record_weekly_attendance('ba000000-0000-0000-0000-000000000021', pg_temp.items(1, 0)) $$,
  'invalid_state', 'لا أسبوع جديد قبل مرور 7 أيام');
select pg_temp.login('ba000000-0000-0000-0000-000000000005');
select lives_ok($$ select public.record_weekly_attendance('ba000000-0000-0000-0000-000000000021', pg_temp.items(1, 0)) $$,
  'الإدارة تصحّح خارج الموعد');
reset role;
select is((select count(*)::int from public.weekly_attendance where circle_id = 'ba000000-0000-0000-0000-000000000021'), 2, 'سجلّان');


-- ---------------------------------------------------------------- كشف الحلقة والإنجاز والتقارير (المرحلتان 2 و3)
set local role authenticated;
select pg_temp.login('ba000000-0000-0000-0000-000000000002');
select is((public.list_circle_day('ba000000-0000-0000-0000-000000000021', null) ->> 'attendance_required')::boolean, false,
  'المعلم في الحلقة الأسبوعية لا يُطلب منه إقرار حضور يومي');
select is(public.list_circle_day('ba000000-0000-0000-0000-000000000021', null) ->> 'recording_mode', 'weekly', 'الكشف يحمل وضع الرصد');
select is((public.list_circle_day('ba000000-0000-0000-0000-000000000021', null) ->> 'scheduled')::boolean, true, 'والتسجيل مفتوح أي يوم');
select is(public.list_circle_day('ba000000-0000-0000-0000-000000000021', null) -> 'students' -> 0 -> 'weekly' ->> 'days_present', '1',
  'وحضور الأسبوع لكل طالب');
select is((public.list_circle_day('ba000000-0000-0000-0000-000000000021', null) -> 'week' ->> 'last_week_end')::date, current_date - 3,
  'وآخر أسبوع قبله');
select lives_ok($$ select public.create_work('ba000000-0000-0000-0000-000000000014', 'ba000000-0000-0000-0000-000000000021',
  'new_memorization', 8, current_date - 1) $$, 'رفع إنجاز الأسبوع متأخراً دون إقرار حضور يومي');
select is(jsonb_array_length(public.my_weekly_due()), 1, 'الرئيسية: الحلقة الأسبوعية في قائمة التذكير');
select is((public.teacher_app_home() -> 'weekly' -> 0 ->> 'next_due')::date, current_date + 7, 'وموعدها في التطبيق');
reset role;
select is((select attendance_days from jsonb_to_recordset(private.get_circle_month_export('ba000000-0000-0000-0000-000000000021',
            date_trunc('month', current_date)::date) -> 'rows') as x(attendance_days int)),
  -- أسبوع اليوم (1) والأسبوع المنتهي قبل 3 أيام (3) إن وقعت نهايته في الشهر نفسه
  1 + case when current_date - 3 >= date_trunc('month', current_date)::date then 3 else 0 end,
  'التقرير الشهري يجمع أيام الحضور الأسبوعية');
select is((select count(*)::int from pg_proc where proname = 'enrollment_state_tick' and prosrc like '%recording_mode = ''daily''%'), 1,
  'الكشف التلقائي لحالة التسجيل يستثني الحلقات الأسبوعية');
select * from finish();
rollback;
