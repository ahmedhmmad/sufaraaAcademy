-- D243 / spec/100 المرحلة د: نسب الحضور على المسجّلين، والحالة في تاريخ، وتشكّل الحلقة (المتوقفون والمنقطعون)، وحالة صف التصدير.
begin;
select plan(9);

create function pg_temp.sid(n int) returns uuid language sql as $$ select ('51000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.enr(n int) returns uuid language sql as $$ select id from public.enrollments where student_id = pg_temp.sid(n) $$;
create function pg_temp.att(n int, d date, st text) returns void language sql as $$
  insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  values (pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', d, st,
          'a0000000-0000-0000-0000-000000000003') $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz');
insert into public.profiles (id, full_name, username, account_kind)
select ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'طالب ' || n, 'st.' || n, 'student' from generate_series(1, 3) n;
insert into public.students (id, profile_id, home_center_id)
select pg_temp.sid(n), ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'c0000000-0000-0000-0000-00000000000a' from generate_series(1, 3) n;
insert into public.enrollments (student_id, circle_id, program, start_date)
select pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 60 from generate_series(1, 3) n;

-- 1 منقطع منذ 10 أيام (غيابه بعدها لا يُحسب، وقبلها يُحسب)، و2 في إجازة منذ اليوم، و3 مسجّل
select private.apply_enrollment_state(pg_temp.enr(1), 'lapsed', null, null, 'auto', 'اختبار', null);
update public.enrollment_state_log set changed_at = now() - interval '10 days' where enrollment_id = pg_temp.enr(1);
select private.apply_enrollment_state(pg_temp.enr(2), 'paused', 'temporary', current_date + 10, 'manual', 'سفر', null);

select is(private.enrollment_state_at(pg_temp.enr(1), current_date - 20), 'regular', 'الحالة قبل أول تغيير: مسجّل');
select is(private.enrollment_state_at(pg_temp.enr(1), current_date - 5), 'lapsed', 'وبعده: منقطع');
select is(private.enrollment_state_at(pg_temp.enr(2), current_date), 'paused/temporary', 'الإجازة');

select ok(not private.attendance_counted(pg_temp.sid(1), 'c1000000-0000-0000-0000-00000000000a', current_date - 5, 'absent'), 'غياب المنقطع لا يُحسب');
select ok(private.attendance_counted(pg_temp.sid(1), 'c1000000-0000-0000-0000-00000000000a', current_date - 20, 'absent'), 'وغيابه قبل الانقطاع يُحسب');
select ok(private.attendance_counted(pg_temp.sid(3), 'c1000000-0000-0000-0000-00000000000a', current_date - 5, 'absent'), 'غياب المسجّل يُحسب');

-- نسبة الحلقة: 3 حاضر، و1 غائب بعد الانقطاع (لا يُحسب) ← 100%
select pg_temp.att(3, current_date, 'present');
select pg_temp.att(1, current_date, 'absent');
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000001', 'aal', 'aal2', 'role', 'authenticated')::text, true);
select is((private.circle_achievement('c1000000-0000-0000-0000-00000000000a') ->> 'attendance_rate')::int, 100, 'نسبة الحلقة على المسجّلين');

select is((select m ->> 'paused' || '/' || (m ->> 'lapsed') from (select private.circle_month_movement('c1000000-0000-0000-0000-00000000000a',
  date_trunc('month', current_date)::date, current_date) m) t), '1/1', 'تشكّل الحلقة: متوقف ومنقطع في آخر الفترة');

select ok((select pg_get_functiondef(p.oid) like '%''state'', private.circle_member_state(%' from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where p.proname = 'get_circle_month_export' and n.nspname = 'private'), 'تصدير الشهر يحمل حالة كل صف');

select * from finish();
rollback;
