-- D113: حذف حلقة أو دورة أُضيفت خطأً: بعد تفريغها من الطلاب، وبلا أعمال أو حضور أو تقارير؛ والصلاحية.
begin;
select plan(10);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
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

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.a', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة خطأ', 'course'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة لها سجلات', 'hifz');
insert into public.courses (circle_id, title, pass_mark) values ('c1000000-0000-0000-0000-00000000000a', 'دورة خطأ', 60);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 5);
insert into public.enrollments (id, student_id, circle_id, start_date) values
  ('e5000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 5),
  ('e5000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', current_date - 5);
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', current_date - 1, 'present', 'a0000000-0000-0000-0000-000000000003');

-- المعلم لا يحذف
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.delete_circle('c1000000-0000-0000-0000-00000000000a')$$), 'forbidden', 'المعلم لا يحذف');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.delete_circle('c1000000-0000-0000-0000-00000000000a')$$), 'invalid_state|circle_has_students', 'لا حذف وفيها طالب');
reset role;
-- تُفرَّغ من الطلاب (يُنهى التسجيل) ثم تُحذف
update public.enrollments set status = 'ended', end_date = current_date where id = 'e5000000-0000-0000-0000-000000000001';
update public.enrollments set status = 'ended', end_date = current_date where id = 'e5000000-0000-0000-0000-000000000002';
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.delete_circle('c1000000-0000-0000-0000-00000000000a') ->> 'deleted')::boolean, true, 'بعد التفريغ تُحذف');
select is(pg_temp.err($$select public.delete_circle('c1000000-0000-0000-0000-00000000000b')$$), 'invalid_state|circle_has_records', 'ولا تُحذف حلقة لها حضور (توقف بدل الحذف)');
reset role;
select is((select count(*)::int from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), 0, 'الحلقة حُذفت');
select is((select count(*)::int from public.courses where circle_id = 'c1000000-0000-0000-0000-00000000000a'), 0, 'وبيانات الدورة معها');
select is((select count(*)::int from public.circles where id = 'c1000000-0000-0000-0000-00000000000b'), 1, 'والأخرى باقية');

-- D115: الحذف القسري للمدير وحده، ومع السجلات
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.delete_circle('c1000000-0000-0000-0000-00000000000b', true)$$), 'forbidden|force_delete_admin_only', 'مشرف المركز لا يحذف قسرياً');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.delete_circle('c1000000-0000-0000-0000-00000000000b', true) ->> 'forced')::boolean, true, 'المدير يحذف حلقة لها حضور');
reset role;
select is((select count(*)::int from public.student_attendance where circle_id = 'c1000000-0000-0000-0000-00000000000b'), 0, 'وحُذف حضورها معها');

select * from finish();
rollback;
