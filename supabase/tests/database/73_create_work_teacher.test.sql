-- D152: لا يسجّل المعلم عملاً باسم زميله ليتجاوز إقرار حضوره (D54، BR-2.0-ج)
begin;
select plan(16);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
-- نص الخطأ مع السبب أو الصلاحية، أو 'no_error'
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'reason', v_detail::jsonb ->> 'permission') end), '');
end
$$;
-- نداء create_work لطالب ونوع ومعلم ويوم
create function pg_temp.work(p_student int, p_kind text, p_teacher text default null, p_off int default 0) returns text language sql as $$
  select format('select public.create_work(%L, %L, %L, 4, p_teacher => %L, p_work_date => %L)',
                '51000000-0000-0000-0000-00000000000' || p_student, 'c1000000-0000-0000-0000-00000000000a', p_kind, p_teacher,
                (now() at time zone 'UTC')::date + p_off)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم لم يقر', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'زميل أقر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب 3', 'student.three', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at)
  select ('51000000-0000-0000-0000-00000000000' || n)::uuid, ('a0000000-0000-0000-0000-00000000001' || n)::uuid,
         'c0000000-0000-0000-0000-00000000000a', current_date - 60
  from generate_series(1, 3) n;
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', 'assistant', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date)
  select id, 'c1000000-0000-0000-0000-00000000000a', current_date - 30 from public.students where home_center_id = 'c0000000-0000-0000-0000-00000000000a';
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
-- الزميل أقرّ اليوم، والمعلم أقرّ أمس فقط
insert into public.teacher_attendance (user_id, center_id, work_date) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date - 1),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date - 1);

-- ===== معلم لم يُقرّ اليوم =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err(pg_temp.work(1, 'review', 'a0000000-0000-0000-0000-000000000004')), 'forbidden|recitation.edit_any',
  'معلم بلا إقرار لا يسجّل باسم زميل أقرّ');
select is(pg_temp.err(pg_temp.work(1, 'new_assignment', 'a0000000-0000-0000-0000-000000000004')), 'forbidden|recitation.edit_any',
  'ولا واجباً باسمه');
select is(pg_temp.err(pg_temp.work(2, 'review', 'a0000000-0000-0000-0000-000000000004', -1)), 'forbidden|recitation.edit_any',
  'ولا ليوم سابق أقرّ فيه الاثنان');
select is(pg_temp.err(pg_temp.work(1, 'review', 'a0000000-0000-0000-0000-000000000002')), 'forbidden|recitation.edit_any',
  'ولا باسم من ليس معلماً للحلقة');
select is(pg_temp.err(pg_temp.work(1, 'review')), 'invalid_state|teacher_attendance_required', 'وباسمه: الإقرار أولاً');
select is(pg_temp.err(pg_temp.work(1, 'review', 'a0000000-0000-0000-0000-000000000003')), 'invalid_state|teacher_attendance_required',
  'وباسمه صراحة: الإقرار أولاً');
reset role;
select is((select count(*)::int from public.student_work where entered_by = 'a0000000-0000-0000-0000-000000000003'), 0,
  'لم يُكتب شيء');

-- ===== بعد إقراره =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select lives_ok($$select public.record_teacher_attendance()$$, 'يُقرّ بحضوره');
select is(pg_temp.err(pg_temp.work(1, 'review', 'a0000000-0000-0000-0000-000000000004')), 'forbidden|recitation.edit_any',
  'وبعد إقراره لا ينسب عملاً إلى زميله');
select is(pg_temp.err(pg_temp.work(1, 'review')), 'no_error', 'ويسجّل باسمه');
select is(pg_temp.err(pg_temp.work(2, 'review', 'a0000000-0000-0000-0000-000000000003')), 'no_error', 'وباسمه صراحة');
reset role;
select is((select count(*)::int from public.student_work
           where entered_by = 'a0000000-0000-0000-0000-000000000003' and teacher_id = entered_by), 2, 'والعملان منسوبان إليه');

-- ===== من يملك recitation.edit_any كما كان =====
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err(pg_temp.work(3, 'review', 'a0000000-0000-0000-0000-000000000004')), 'no_error', 'المشرف يُسند إلى معلم أقرّ');
reset role;
delete from public.teacher_attendance
 where user_id = 'a0000000-0000-0000-0000-000000000003' and work_date = (now() at time zone 'UTC')::date;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err(pg_temp.work(3, 'new_memorization', 'a0000000-0000-0000-0000-000000000003')), 'invalid_state|teacher_attendance_required',
  'ولا يُسند إلى معلم لم يُقرّ');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err(pg_temp.work(3, 'new_assignment', 'a0000000-0000-0000-0000-000000000004')), 'no_error', 'والمدير يُسند');
reset role;
select is((select count(*)::int from public.student_work
           where student_id = '51000000-0000-0000-0000-000000000003' and teacher_id = 'a0000000-0000-0000-0000-000000000004'), 2,
  'وإسناد المشرف والمدير محفوظ');

select * from finish();
rollback;
