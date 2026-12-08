-- D248 / spec/103: تقرير تسجيل الحلقات اليومي (خريطة «متابعة التسجيل»).
-- المسجَّل = طالب منضمّ له حضور (حاضر/غائب/معذور...) أو عمل غير ملغى في اليوم؛ «لا حصة» لا يُحسب؛ الأسبوعية بشارة تأخر.
begin;
select plan(21);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.sid(n int) returns uuid language sql as $$ select ('53000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
-- خلية (حلقة، يوم) من التقرير كله، أو null
create function pg_temp.cell(p_circle uuid, p_day date) returns jsonb language sql as $$
  select d from jsonb_array_elements(
    (select c -> 'days' from jsonb_array_elements(private.circle_recording_report(current_date - 10, current_date, null, null) -> 'circles') c
      where (c ->> 'circle_id')::uuid = p_circle)) d
   where d ->> 'day' = p_day::text
$$;
create function pg_temp.circ(p_circle uuid) returns jsonb language sql as $$
  select c from jsonb_array_elements(private.circle_recording_report(current_date - 10, current_date, null, null) -> 'circles') c
   where (c ->> 'circle_id')::uuid = p_circle
$$;
create function pg_temp.att(n int, p_circle uuid, d date, st text) returns void language sql as $$
  insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  values (pg_temp.sid(n), p_circle, 'c0000000-0000-0000-0000-00000000000a', d, st, 'a0000000-0000-0000-0000-000000000003') $$;
create function pg_temp.work(n int, p_circle uuid, d date, voided boolean) returns void language sql as $$
  insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, voided_at, void_reason)
  values (pg_temp.sid(n), p_circle, 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', d, 'review', 2,
          case when voided then now() end, case when voided then 'خطأ إدخال' end) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');

-- H: تحفيظ يومي مجدول كل الأيام | C: دورة | U: تحفيظ بلا جدول | E: انضمام وانتهاء | P: متوقف | W,W2: أسبوعيتان
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة H', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة C', 'course', 'mixed', array[]::text[]),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000a', 'حلقة U', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-00000000000a', 'حلقة E', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-00000000000e', 'c0000000-0000-0000-0000-00000000000a', 'حلقة P', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-00000000000f', 'c0000000-0000-0000-0000-00000000000a', 'حلقة W', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-000000000010', 'c0000000-0000-0000-0000-00000000000a', 'حلقة W2', 'hifz', 'mixed', array['hifz']);
update public.circles set recording_mode = 'weekly', recording_mode_since = current_date - 60
 where id in ('c1000000-0000-0000-0000-00000000000f', 'c1000000-0000-0000-0000-000000000010');
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
select c, w, current_date - 60 from unnest(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000b',
  'c1000000-0000-0000-0000-00000000000d', 'c1000000-0000-0000-0000-00000000000e']::uuid[]) c, generate_series(1, 7) w;

insert into public.profiles (id, full_name, username, account_kind)
select ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'طالب ' || n, 'st.' || n, 'student' from generate_series(1, 13) n;
insert into public.students (id, profile_id, home_center_id)
select pg_temp.sid(n), ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'c0000000-0000-0000-0000-00000000000a' from generate_series(1, 13) n;

-- H: الطلاب 1-4 | C: 5-6 | U: 8 | E: 9 يبدأ قبل يومين، و10 انتهى قبل 5 أيام | P: 11 و12 | W: 7 | W2: 13
insert into public.enrollments (student_id, circle_id, program, start_date)
select pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 30 from generate_series(1, 4) n;
insert into public.enrollments (student_id, circle_id, program, start_date)
select pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000b', 'hifz', current_date - 30 from generate_series(5, 6) n;
insert into public.enrollments (student_id, circle_id, program, start_date) values
  (pg_temp.sid(8), 'c1000000-0000-0000-0000-00000000000c', 'hifz', current_date - 30),
  (pg_temp.sid(9), 'c1000000-0000-0000-0000-00000000000d', 'hifz', current_date - 2),
  (pg_temp.sid(7), 'c1000000-0000-0000-0000-00000000000f', 'hifz', current_date - 30),
  (pg_temp.sid(13), 'c1000000-0000-0000-0000-000000000010', 'hifz', current_date - 30);
insert into public.enrollments (student_id, circle_id, program, start_date)
select pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000e', 'hifz', current_date - 30 from generate_series(11, 12) n;
insert into public.enrollments (student_id, circle_id, program, start_date, end_date, status)
values (pg_temp.sid(10), 'c1000000-0000-0000-0000-00000000000d', 'hifz', current_date - 30, current_date - 5, 'ended');

-- المتوقف إجازةً: الطالب 12 من اليوم (كما في الاختبار 128)
select private.apply_enrollment_state((select id from public.enrollments where student_id = pg_temp.sid(12)), 'paused', 'temporary',
  current_date + 10, 'manual', 'سفر', null);
-- إلغاء حصة H قبل 4 أيام
insert into public.circle_cancellations (circle_id, work_date, reason) values ('c1000000-0000-0000-0000-00000000000a', current_date - 4, 'ظرف طارئ');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');

-- 1) حاضر وغائب ومعذور مسجَّلون، والرابع بلا شيء
select pg_temp.att(1, 'c1000000-0000-0000-0000-00000000000a', current_date - 1, 'present');
select pg_temp.att(2, 'c1000000-0000-0000-0000-00000000000a', current_date - 1, 'absent');
select pg_temp.att(3, 'c1000000-0000-0000-0000-00000000000a', current_date - 1, 'excused');
select is(pg_temp.cell('c1000000-0000-0000-0000-00000000000a', current_date - 1),
  jsonb_build_object('day', (current_date - 1)::text, 'enrolled', 4, 'recorded', 3, 'no_session', false),
  'حاضر وغائب ومعذور يُحسبون مسجَّلين');

-- 2) عمل بلا حضور، 3) عمل ملغى لا يُحسب
select pg_temp.work(4, 'c1000000-0000-0000-0000-00000000000a', current_date - 2, false);
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000a', current_date - 2) ->> 'recorded')::int, 1, 'سجل عمل بلا حضور يُحسب');
select pg_temp.work(4, 'c1000000-0000-0000-0000-00000000000a', current_date - 3, true);
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000a', current_date - 3) ->> 'recorded')::int, 0, 'سجل عمل ملغى لا يُحسب');

-- 4) يوم غير مجدول بلا سجلات، 5) يوم ملغى، 6) غير مجدول وفيه سجل
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000c', current_date - 1) ->> 'no_session')::boolean, true, 'يوم غير مجدول بلا سجلات: لا حصة');
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000a', current_date - 4) ->> 'no_session')::boolean, true, 'يوم ملغى: لا حصة');
select pg_temp.att(8, 'c1000000-0000-0000-0000-00000000000c', current_date - 5, 'present');
select is(pg_temp.cell('c1000000-0000-0000-0000-00000000000c', current_date - 5),
  jsonb_build_object('day', (current_date - 5)::text, 'enrolled', 1, 'recorded', 1, 'no_session', false),
  'يوم غير مجدول فيه سجل: حصة');

-- 7) الانضمام والانتهاء (E: 10 انتهى قبل 5 أيام، و9 يبدأ قبل يومين)
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000d', current_date - 6) ->> 'enrolled')::int, 1, 'قبل انتهاء الانضمام يُحسب');
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000d', current_date - 3) ->> 'enrolled')::int, 0, 'بين الانتهاء والبدء: لا منضمّين');
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000d', current_date - 1) ->> 'enrolled')::int, 1, 'بعد البدء يُحسب');

-- 8) المتوقف إجازةً لا يدخل المنضمّين ما لم يُسجَّل له شيء
select is(pg_temp.cell('c1000000-0000-0000-0000-00000000000e', current_date),
  jsonb_build_object('day', current_date::text, 'enrolled', 1, 'recorded', 0, 'no_session', false), 'المتوقف إجازةً خارج المنضمّين');
-- عمل قديم سُجّل قبل منع الرصد للمتوقف (تعديل D244، 20261212000201): يُدرج والمنع معطَّل مؤقتاً
alter table public.student_work disable trigger trg_work_refuse_inactive_state;
select pg_temp.work(12, 'c1000000-0000-0000-0000-00000000000e', current_date, false);
alter table public.student_work enable trigger trg_work_refuse_inactive_state;
select is(pg_temp.cell('c1000000-0000-0000-0000-00000000000e', current_date),
  jsonb_build_object('day', current_date::text, 'enrolled', 2, 'recorded', 1, 'no_session', false), 'ويدخل إن سُجّل له عمل (الحضور يُتخطّى للمتوقف، D244)');

-- 9) الدورة: الحضور وحده (حضور للطالب 5، وعمل للطالب 6 لا يُحسب)
select pg_temp.att(5, 'c1000000-0000-0000-0000-00000000000b', current_date - 1, 'present');
select pg_temp.work(6, 'c1000000-0000-0000-0000-00000000000b', current_date - 1, false);
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000b', current_date - 1) ->> 'recorded')::int, 1, 'الدورة: الحضور وحده');

-- 10) الأسبوعية: W رُصدت قبل 3 أيام، وW2 قبل 20 يوماً
insert into public.weekly_attendance (student_id, circle_id, center_id, week_start, week_end, days_present, days_absent, entered_by)
values (pg_temp.sid(7), 'c1000000-0000-0000-0000-00000000000f', 'c0000000-0000-0000-0000-00000000000a', current_date - 9, current_date - 3, 5, 1,
        'a0000000-0000-0000-0000-000000000003'),
       (pg_temp.sid(13), 'c1000000-0000-0000-0000-000000000010', 'c0000000-0000-0000-0000-00000000000a', current_date - 26, current_date - 20, 5, 1,
        'a0000000-0000-0000-0000-000000000003');
select is((pg_temp.circ('c1000000-0000-0000-0000-00000000000f') ->> 'weekly')::boolean, true, 'الحلقة الأسبوعية موسومة');
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000f', current_date - 3) ->> 'recorded')::int, 1, 'يوم نهاية الأسبوع المرصود: مسجَّل');
select is((pg_temp.cell('c1000000-0000-0000-0000-00000000000f', current_date - 2) ->> 'no_session')::boolean, true, 'بقية أيام الأسبوع: لا حصة وليست صفراً');
select is(pg_temp.circ('c1000000-0000-0000-0000-00000000000f') -> 'weekly_overdue_days', 'null'::jsonb, 'رصد حديث: لا تأخر');
select is((pg_temp.circ('c1000000-0000-0000-0000-000000000010') ->> 'weekly_overdue_days')::int, 13, 'آخر رصد قبل 20 يوماً: متأخر 13 يوماً');

-- 11) سقف الفترة 125 يوماً
select throws_ok($$select private.circle_recording_report(current_date - 125, current_date, null, null)$$, null, null, 'فترة 126 يوماً ترفض');
select lives_ok($$select private.circle_recording_report(current_date - 124, current_date, null, null)$$, 'فترة 125 يوماً تقبل');

-- 12) النطاق: مشرف مركز آخر وموظف بلا دور لا يريان حلقات المركز أ
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(jsonb_array_length(private.circle_recording_report(current_date - 3, current_date, null, null) -> 'circles'), 0, 'مشرف مركز آخر لا يرى الحلقات');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(jsonb_array_length(private.circle_recording_report(current_date - 3, current_date, null, null) -> 'circles'), 0, 'موظف بلا دور لا يرى الحلقات');

select * from finish();
rollback;
