-- D142: الدورة = حضور وغياب + كتاب معتمد بعدد صفحاته. يضبطه من يدير الدورات، فيحمله طلابها، ويُسجَّل لهم «قراءة» من صفحة إلى صفحة
-- منه فقط، ويُحسب تقدمهم بنسبة الصفحات؛ ولا حفظ ولا مراجعة في الدورة، ولا ينزل عدد الصفحات عن أعلى صفحة مسجّلة.
begin;
select plan(14);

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

insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم الدورة', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.programs (id, name, type, code) values ('b0000000-0000-0000-0000-000000000001', 'دورة القراءة العربية تجربة', 'course', 'C91');
insert into public.circles (id, center_id, name, type, program_id) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة القراءة', 'course', 'b0000000-0000-0000-0000-000000000001');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 400, '16:00', '18:00' from generate_series(1, 7) d;
insert into public.teacher_attendance (user_id, center_id, work_date, status, source)
  values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', current_date, 'present', 'self');

set local role authenticated;
-- 1) بلا كتاب: لا قراءة في الدورة
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$ select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'reading', null, null, 1, 3) $$),
  'invalid_state', 'دورة بلا كتاب: لا تُسجَّل قراءة');
select is(pg_temp.err($$ select public.set_course_book('b0000000-0000-0000-0000-000000000001', 'القراءة العربية', 40) $$), 'forbidden', 'المعلم لا يضبط كتاب الدورة');

-- 2) المدير يضبط الكتاب فيحمله طلاب الدورة
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is((public.set_course_book('b0000000-0000-0000-0000-000000000001', ' القراءة العربية ', 40) ->> 'book_pages')::int, 40, 'المدير يضبط الكتاب وعدد صفحاته');
reset role;
select ok((select e.program is not null from public.enrollments e where e.student_id = '51000000-0000-0000-0000-000000000001'), 'تسجيل الطالب في الدورة يحمل كتابها');
select is((select count(*)::int from public.hifz_programs where course_program_id is not null and active), 0, 'كتاب الدورة لا يظهر في برامج التحفيظ النشطة');
set local role authenticated;

-- 3) المعلم يسجّل قراءة من الكتاب، فيُحسب التقدم
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is((public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'reading', null, null, 1, 10) ->> 'kind'), 'reading',
  'قراءة من صفحة 1 إلى 10');
reset role;
select is((select percent from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001'), 25.00::numeric, 'التقدم 10 من 40 = 25%');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$ select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4) $$),
  'invalid_state', 'لا حفظ في الدورة');

-- 4) القراءة في يوم الحلقة وتقرير الشهر
select is((public.list_circle_day('c1000000-0000-0000-0000-00000000000a', null) -> 'students' -> 0 -> 'program_info' ->> 'book_pages')::int, 40, 'يوم الدورة يعرض كتابها');
select is((public.get_circle_month_export('c1000000-0000-0000-0000-00000000000a', date_trunc('month', current_date)::date) -> 'rows' -> 0 ->> 'reading_to')::int, 10,
  'تقرير الشهر يحمل صفحات القراءة');

-- 5) تعديل الكتاب: لا ينزل عن أعلى صفحة مسجّلة، والزيادة تعيد حساب النسبة، ولا يُزال وهو مستعمل
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$ select public.set_course_book('b0000000-0000-0000-0000-000000000001', 'القراءة العربية', 8) $$), 'invalid_state', 'لا ينزل عن أعلى صفحة مسجّلة');
select ok(public.set_course_book('b0000000-0000-0000-0000-000000000001', 'القراءة العربية', 50) is not null, 'زيادة الصفحات مقبولة');
reset role;
select is((select percent from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001'), 20.00::numeric, 'وتُعاد النسبة: 10 من 50');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$ select public.set_course_book('b0000000-0000-0000-0000-000000000001', '', null) $$), 'invalid_state', 'لا يُزال كتاب سُجّلت منه صفحات');

select * from finish();
rollback;
