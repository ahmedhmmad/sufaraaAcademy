-- D246 / spec/102: «نشاط» خيار ثالث في الحضور — للطالب وللحلقة (المختارون بنشاط والباقون غائبون)، ويُحسب حضوراً،
-- ولا يُحتسب في المتوقَّع، والمتوقف إجازةً يُتخطّى.
begin;
select plan(12);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.sid(n int) returns uuid language sql as $$ select ('52000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.att(n int) returns text language sql as $$
  select status || coalesce('|' || activity, '') from public.student_attendance where student_id = pg_temp.sid(n) and work_date = current_date $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000012', 'مشرف', 'sup.b', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.circles (id, center_id, name, type, plan_pages_per_day) values
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب', 'hifz', 1);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
select 'c1000000-0000-0000-0000-00000000000b', w, current_date - 10 from generate_series(1, 7) w;
insert into public.profiles (id, full_name, username, account_kind)
select ('a2000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'طالب ' || n, 'stb.' || n, 'student' from generate_series(1, 4) n;
insert into public.students (id, profile_id, home_center_id)
select pg_temp.sid(n), ('a2000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'c0000000-0000-0000-0000-00000000000b' from generate_series(1, 4) n;
insert into public.enrollments (student_id, circle_id, program, start_date)
select pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000b', 'hifz', current_date - 10 from generate_series(1, 4) n;
-- 4: في إجازة مؤقتة
update public.enrollments set attendance_state = 'paused', pause_reason = 'temporary', expected_return = current_date + 5,
  state_since = current_date - 1 where student_id = pg_temp.sid(4);

select pg_temp.login('a0000000-0000-0000-0000-000000000012');
set local role authenticated;

-- نشاط لطالب واحد
select public.record_student_attendance('c1000000-0000-0000-0000-00000000000b',
  jsonb_build_array(jsonb_build_object('student_id', pg_temp.sid(1), 'status', 'present', 'activity', '  مسابقة  ')));
select is(pg_temp.att(1), 'present|مسابقة', 'نشاط الطالب حضور بنصه');
-- بدون المفتاح يبقى النشاط (التطبيق القديم)
select public.record_student_attendance('c1000000-0000-0000-0000-00000000000b',
  jsonb_build_array(jsonb_build_object('student_id', pg_temp.sid(1), 'status', 'present')));
select is(pg_temp.att(1), 'present|مسابقة', 'إعادة الحضور بلا مفتاح النشاط تبقيه');
-- الغياب يزيله
select public.record_student_attendance('c1000000-0000-0000-0000-00000000000b',
  jsonb_build_array(jsonb_build_object('student_id', pg_temp.sid(1), 'status', 'absent')));
select is(pg_temp.att(1), 'absent', 'الغائب لا نشاط له');

-- نشاط الحلقة: 1 و2 شهداه، و3 لا (غائب)، و4 في إجازة (يُتخطّى)
select public.record_circle_activity('c1000000-0000-0000-0000-00000000000b', 'رحلة', array[pg_temp.sid(1), pg_temp.sid(2), pg_temp.sid(4)]);
select is(pg_temp.att(1), 'present|رحلة', 'المختار حاضر بنشاط الحلقة');
select is(pg_temp.att(2), 'present|رحلة', 'والمختار الثاني');
select is(pg_temp.att(3), 'absent', 'غير المختار غائب (ق-3)');
select is(pg_temp.att(4), null, 'المتوقف إجازةً لا يُسجَّل له شيء (D244)');
select is((select text from public.circle_day_activities where circle_id = 'c1000000-0000-0000-0000-00000000000b'), 'رحلة', 'نشاط الحلقة في رأس اليوم');

-- ق-2: المتوقَّع = جلسات (اليوم فقط: الحلقة أُنشئت اليوم) × 4 مسجّلين − يوما نشاط = 2
select is((select (public.circle_achievement('c1000000-0000-0000-0000-00000000000b') ->> 'expected_pages')::numeric),
  2::numeric, 'يوما النشاط لا يُحتسبان في المتوقَّع');
-- ق-1: النشاط حضور في النسبة (2 حاضران من 3)
select is((select (public.circle_achievement('c1000000-0000-0000-0000-00000000000b') ->> 'attendance_rate')::int), 67, 'النشاط يُحسب حضوراً');

-- الحذف يبقيهم حاضرين بلا نشاط
select public.delete_circle_activity('c1000000-0000-0000-0000-00000000000b', current_date);
select is(pg_temp.att(2), 'present', 'حذف نشاط الحلقة يبقي الحضور');
select throws_ok($$select public.record_circle_activity('c1000000-0000-0000-0000-00000000000b', ' ', array[pg_temp.sid(1)])$$,
  'P0001', null, 'النص إلزامي');
reset role;

select * from finish();
rollback;
