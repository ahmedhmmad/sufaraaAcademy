-- D80: تصدير تقرير الحلقة/الدورة الشهري: الصلاحية (المدير والسكرتير للجميع، مشرف المركز لمركزه، المعلم لحلقاته) وصحة الأرقام.
-- الشهر المختبَر هو الشهر الماضي كاملاً (لا يتأثر بيوم التشغيل).
begin;
select plan(30);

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
create function pg_temp.mdays() returns int language sql as $$ select extract(day from (pg_temp.m0() + interval '1 month' - interval '1 day'))::int $$;
create function pg_temp.d(p_day int) returns date language sql as $$ select pg_temp.m0() + (p_day - 1) $$;
create function pg_temp.ex(p_circle text) returns jsonb language sql as $$ select public.get_circle_month_export(p_circle::uuid, pg_temp.m0()) $$;
create function pg_temp.row_of(j jsonb, p_student text) returns jsonb language sql as $$
  select x from jsonb_array_elements(j -> 'rows') x where x ->> 'student_id' = p_student
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone, birth_date) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'secretary.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000008', 'مشرف عام', 'gen.sup', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'محفظ الحلقة', 'teacher.hifz', 'staff', '+201000000003', null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم الدورة', 'teacher.course', 'staff', '+201000000004', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student', null, '2012-03-04'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student', null, null),
  ('a0000000-0000-0000-0000-000000000013', 'طالب دورة', 'student.three', 'student', null, '2010-01-15');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000009', 'secretary'),
  ('a0000000-0000-0000-0000-000000000008', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.staff_details (user_id, whatsapp) values ('a0000000-0000-0000-0000-000000000004', '+966500000004');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.student_details (student_id, memorized_juz) values ('51000000-0000-0000-0000-000000000002', 7);
insert into public.circles (id, center_id, name, type, curriculum, start_date) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة الفجر', 'hifz', null, null),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة التجويد', 'course', 'تحفة الأطفال', current_date - 100);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', current_date - 400);
-- الحلقة تنعقد كل أيام الأسبوع 16:00–18:00، ويوم واحد ملغى؛ والدورة كذلك بلا إلغاء
insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
  select c, d, current_date - 400, '16:00', '18:00' from generate_series(1, 7) d,
         unnest(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000b']::uuid[]) c;
insert into public.circle_cancellations (circle_id, work_date, reason) values ('c1000000-0000-0000-0000-00000000000a', pg_temp.d(10), 'عطلة رسمية');
-- المحفظ أقرّ حضوره ثلاثة أيام (وأحدها معذور لا يُعدّ حضوراً)
insert into public.teacher_attendance (user_id, center_id, work_date, status, source, correction_reason) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.d(1), 'present', 'self', null),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.d(2), 'present', 'self', null),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.d(3), 'present', 'self', null),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.d(4), 'excused', 'correction', 'مرض');
-- حفظ الطالب الأول: الفاتحة 1 ← 7 ثم البقرة حتى الآية 13 (الفهرس 20)؛ ومراجعة؛ وسجل ملغى لا يُعدّ
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, voided_at, void_reason) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', pg_temp.d(1), 'new_memorization', 4, 1, 7, null, null),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', pg_temp.d(5), 'new_memorization', 6, 8, 20, null, null),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', pg_temp.d(6), 'new_memorization', 40, 21, 60, now(), 'خطأ'),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', pg_temp.d(2), 'review', 8, null, null, null, null);
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', pg_temp.d(n), s, 'a0000000-0000-0000-0000-000000000003'
  from (values (1, 'present'), (2, 'present'), (3, 'late'), (4, 'absent'), (5, 'excused')) v(n, s);
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select '51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', pg_temp.d(n), s, 'a0000000-0000-0000-0000-000000000004'
  from (values (1, 'present'), (2, 'absent'), (3, 'absent')) v(n, s);
-- تقرير شهري بملاحظة ووقت تحفيظ
insert into public.monthly_reports (id, circle_id, center_id, teacher_id, period, memorization_time) values
  ('e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', pg_temp.m0(), 'بعد العصر');
insert into public.monthly_report_rows (report_id, student_id, teacher_notes) values
  ('e0000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'ممتاز ومتقن');

-- ======================= الصلاحية =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.ex('c1000000-0000-0000-0000-00000000000a')$$), 'no_error', 'مدير الأكاديمية يصدّر حلقة التحفيظ');
select is(jsonb_array_length(public.list_exportable_circles()), 2, 'ويرى كل الحلقات في قائمة التصدير');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.ex('c1000000-0000-0000-0000-00000000000b')$$), 'no_error', 'السكرتير العام يصدّر الدورة');
select is(jsonb_array_length(public.list_exportable_circles()), 2, 'ويرى كل الحلقات');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.ex('c1000000-0000-0000-0000-00000000000a')$$), 'no_error', 'D87: المشرف العام يصدّر كالمدير والسكرتير');
select is(jsonb_array_length(public.list_exportable_circles()), 2, 'وتظهر له الحلقات كلها');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.ex('c1000000-0000-0000-0000-00000000000b')$$), 'no_error', 'مشرف المركز يصدّر حلقات مركزه');
select is(jsonb_array_length(public.list_exportable_circles()), 2, 'ويرى حلقات مركزه كلها');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.ex('c1000000-0000-0000-0000-00000000000a')$$), 'forbidden', 'مشرف مركز آخر لا يصدّر');
select is(jsonb_array_length(public.list_exportable_circles()), 0, 'ولا يرى حلقات غير مركزه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.ex('c1000000-0000-0000-0000-00000000000a')$$), 'no_error', 'المحفظ يصدّر حلقته');
select is(pg_temp.err($$select pg_temp.ex('c1000000-0000-0000-0000-00000000000b')$$), 'forbidden', 'ولا يصدّر دورة زميله');
select is((select x ->> 'name' from jsonb_array_elements(public.list_exportable_circles()) x), 'حلقة الفجر', 'وقائمته حلقته هو فقط');

-- ======================= أرقام حلقة التحفيظ =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table h as select pg_temp.ex('c1000000-0000-0000-0000-00000000000a') as j;
select is((select j -> 'teacher' ->> 'name' from h), 'محفظ الحلقة', 'اسم المحفظ');
select is((select j -> 'teacher' ->> 'whatsapp' from h), '+201000000003', 'واتساب المحفظ (جواله إن لم يُسجَّل واتساب)');
select is((select (j ->> 'working_days')::int from h), pg_temp.mdays() - 1, 'أيام الدوام: أيام الشهر المجدولة دون اليوم الملغى');
select is((select (j ->> 'teacher_absent_days')::int from h), pg_temp.mdays() - 1 - 3, 'غياب المحفظ: أيام الدوام بلا إقرار حضور (المعذور غياب)');
select is((select j ->> 'time' from h), 'بعد العصر', 'وقت التحفيظ من التقرير الشهري إن وُجد');
select is((select j -> 'center' ->> 'name' from h), 'مركز أ', 'اسم المركز');
select is((select (pg_temp.row_of(j, '51000000-0000-0000-0000-000000000001') ->> 'from_idx')::int from h), 1, 'من: أول موضع حفظ في الشهر');
select is((select (pg_temp.row_of(j, '51000000-0000-0000-0000-000000000001') ->> 'to_idx')::int from h), 20, 'إلى: آخر موضع حفظ (الملغى لا يُعدّ)');
select is((select (pg_temp.row_of(j, '51000000-0000-0000-0000-000000000001') ->> 'new_quarters')::numeric from h), 11::numeric, 'صفحات الحفظ بالأرباع: الفرق من الفاتحة 1 إلى البقرة 13 (D312)، والملغى لا يُعدّ');
select is((select (pg_temp.row_of(j, '51000000-0000-0000-0000-000000000001') ->> 'review_quarters')::numeric from h), 8::numeric, 'المراجعة');
select is((select (pg_temp.row_of(j, '51000000-0000-0000-0000-000000000001') ->> 'attendance_days')::int from h), 4, 'أيام الحضور: المتأخر والمعذور يُحفظان حاضراً (D185)');
select is((select pg_temp.row_of(j, '51000000-0000-0000-0000-000000000001') ->> 'notes' from h), 'ممتاز ومتقن', 'الملاحظات من التقرير الشهري');
select is((select (pg_temp.row_of(j, '51000000-0000-0000-0000-000000000002') ->> 'memorized_juz')::int from h), 7, 'الحفظ بالكامل من بيانات الطالب');

-- ======================= أرقام الدورة =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
create temp table k as select pg_temp.ex('c1000000-0000-0000-0000-00000000000b') as j;
select is((select j -> 'circle' ->> 'curriculum' from k), 'تحفة الأطفال', 'الكتاب المقرر');
select is((select j -> 'teacher' ->> 'whatsapp' from k), '+966500000004', 'واتساب المعلم من بياناته');
select is((select pg_temp.row_of(j, '51000000-0000-0000-0000-000000000003') ->> 'birth_date' from k), '2010-01-15', 'تاريخ ميلاد الطالب');
select is((select (pg_temp.row_of(j, '51000000-0000-0000-0000-000000000003') ->> 'absence_days')::int from k), 2, 'أيام غياب الطالب');

select * from finish();
rollback;
