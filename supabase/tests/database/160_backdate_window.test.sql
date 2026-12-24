-- spec/124: مهلة التسجيل لأيام سابقة: رقم واحد للأكاديمية، يضبطه مدير النظام وحده، ويسري على المعلم فوراً
begin;
select plan(12);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف عام', 'general.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 120);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 120 from generate_series(1, 7) d;

select is(private.teacher_backdate_days('c0000000-0000-0000-0000-00000000000a'), 7, 'الافتراضي أسبوع');

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.set_backdate_window(30)$$, 'P0001', 'forbidden', 'المشرف العام لا يغيّرها');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$select public.set_backdate_window(30)$$, 'P0001', 'forbidden', 'ولا المعلم');
select throws_ok($$select public.record_teacher_attendance(p_work_date => current_date - 10)$$, 'P0001', 'validation_failed', 'قبل التوسيع: 10 أيام مرفوضة');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select throws_ok($$select public.set_backdate_window(91)$$, 'P0001', 'validation_failed', 'فوق 90 مرفوض');
select throws_ok($$select public.set_backdate_window(-1)$$, 'P0001', 'validation_failed', 'والسالب مرفوض');
select is(public.set_backdate_window(14) ->> 'days', '14', 'المدير يوسّعها');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select lives_ok($$select public.record_teacher_attendance(p_work_date => current_date - 10)$$, 'بعد التوسيع: يُقبل');
select is(public.list_teacher_day() ->> 'min_date', (current_date - 14)::text, 'وأقدم يوم في منتقي التاريخ يتبعها');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.set_backdate_window(3) ->> 'days', '3', 'ويقلّصها');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$select public.record_teacher_attendance(p_work_date => current_date - 4)$$, 'P0001', 'validation_failed', 'بعد التقليص: 4 أيام مرفوضة');
select is(public.backdate_window_settings() ->> 'days', '3', 'القيمة المقروءة');
reset role;

select * from finish();
rollback;
