-- D171 (spec/70): مفتاح «فتح الحلقات بلا جدول». مفعَّل: حلقة بلا جدول تقبل الإقرار والحضور والرصد، ويُعدّ يومها يوم انعقاد في التقارير
-- بما سُجّل فيه. مطفأ: القاعدة الأصلية. والإلغاء والغياب المشتق والصلاحية كما هي.
begin;
select plan(18);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'UTC')::date $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم 2', 'teacher.two', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', 'm', null);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
-- حلقتان بلا جدول إطلاقاً: أ1 للمعلم 1 وأ2 للمعلم 2
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ2', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 30);

create temp table t (k text, v jsonb);
grant all on t to authenticated;

-- ===== المفتاح مفعَّل عند النشر =====
select is(public.circles_open_settings() ->> 'open', 'true', 'المفتاح مفعَّل افتراضياً');
select is((select count(*)::int from private.teacher_due_circles('a0000000-0000-0000-0000-000000000003', pg_temp.today())), 0,
  'الغياب المشتق على الجدول الحقيقي: الحلقة بلا جدول ليست مستحقة');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(jsonb_array_length(public.list_teacher_day() -> 'circles'), 1, 'حلقته بلا جدول تظهر له اليوم');
select is((public.record_teacher_attendance() ->> 'already_recorded')::boolean, false, 'يقرّ بحضوره في حلقة بلا جدول');
select is((public.list_circle_day('c1000000-0000-0000-0000-00000000000a') ->> 'scheduled')::boolean, true, 'شاشة الحلقة: مفتوحة للرصد');
select is((public.record_student_attendance('c1000000-0000-0000-0000-00000000000a', jsonb_build_array(
  jsonb_build_object('student_id', '51000000-0000-0000-0000-000000000001', 'status', 'present'))) ->> 'count')::int, 1, 'يسجّل حضور الطلاب');
select isnt((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4) ->> 'id'), null,
  'ويرصد الحفظ');
insert into t select 'dev', public.register_device('android', '0.4.9', encode(decode(repeat('11', 32), 'hex'), 'base64'));
insert into t select 'snap', public.teacher_offline_snapshot(((select v from t where k = 'dev') ->> 'device_id')::uuid);
select is(jsonb_array_length((select v from t where k = 'snap') -> 'circles' -> 0 -> 'slots'), 7,
  'لقطة التطبيق: أيام الأسبوع كلها فيعمل التطبيق دون اتصال بنسخه المثبتة');
select is(pg_temp.err($$select public.set_circles_open(false)$$), 'forbidden', 'المعلم لا يغيّر المفتاح');
reset role;

-- التقارير: اليوم الذي سُجّل فيه حضور أو رصد يوم انعقاد، والحلقة الأخرى بلا تسجيل ليست كذلك
select is(private.circle_met_on('c1000000-0000-0000-0000-00000000000a', pg_temp.today()), true, 'يوم سُجّل فيه حضور ورصد = يوم انعقاد');
select is(private.circle_met_on('c1000000-0000-0000-0000-00000000000b', pg_temp.today()), false, 'حلقة بلا جدول ولا تسجيل: لا انعقاد');
-- تسجيل بلا إقرار المعلم (كإجماليات الشهر المستوردة من تقارير المعلمين) لا يجعل اليوم يوم انعقاد
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', pg_temp.today() - 5, 'present', 'a0000000-0000-0000-0000-000000000001');
select is(private.circle_met_on('c1000000-0000-0000-0000-00000000000a', pg_temp.today() - 5), false, 'تسجيل بلا إقرار المعلم: لا انعقاد');
select is((select count(*)::int from jsonb_array_elements(public.student_attendance_register('c1000000-0000-0000-0000-00000000000a', date_trunc('month', pg_temp.today())::date) -> 'days') d
           where (d ->> 'scheduled')::boolean), 1, 'سجل الحضور الشهري يعدّ ذلك اليوم منعقداً');

-- الإلغاء يبقى مقفلاً مع المفتاح
insert into public.circle_cancellations (circle_id, work_date, reason) values ('c1000000-0000-0000-0000-00000000000b', pg_temp.today(), 'عطلة');
select is((select count(*)::int from private.teacher_open_circles('a0000000-0000-0000-0000-000000000004', pg_temp.today())), 0, 'الحلقة الملغاة في يومها مقفلة');

-- ===== المدير يطفئ المفتاح: القاعدة الأصلية =====
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(public.set_circles_open(false) ->> 'open', 'false', 'المدير يطفئ المفتاح');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4)$$),
  'invalid_state|circle_not_scheduled', 'مطفأ: لا رصد لحلقة بلا جدول');
select is((public.list_circle_day('c1000000-0000-0000-0000-00000000000a') ->> 'scheduled')::boolean, false, 'مطفأ: شاشة الحلقة مقفلة');
reset role;
select is(private.circle_met_on('c1000000-0000-0000-0000-00000000000a', pg_temp.today()), true,
  'ما سُجّل قبل الإطفاء يبقى يوم انعقاد في التقارير');

select * from finish();
rollback;
