-- spec/99 د: تغيير برنامج عدة طلاب في الحلقة دفعة واحدة: ذرّي، وبالصلاحية، ويُسجَّل في فترات البرنامج والتدقيق، ويتخطى من برنامجه هو المختار
begin;
select plan(8);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000003', 'موظف', 'staff.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب أ', 'student.one', 'student', true),
  ('a0000000-0000-0000-0000-000000000008', 'طالب ب', 'student.two', 'student', true),
  ('a0000000-0000-0000-0000-000000000009', 'طالب ج', 'student.three', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ2', 'hifz', 'mixed');
insert into public.enrollments (id, student_id, circle_id, start_date, program) values
  ('e1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 10, 'hifz'),
  ('e1000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 10, 'arabic_reading'),
  ('e1000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', current_date - 10, 'hifz');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.set_enrollments_program('c1000000-0000-0000-0000-00000000000a', array['e1000000-0000-0000-0000-000000000001']::uuid[], 'tathbeet')$$),
  'forbidden', 'بلا enrollments.manage: مرفوض');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.set_enrollments_program('c1000000-0000-0000-0000-00000000000a', array['e1000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000003']::uuid[], 'tathbeet')$$),
  'not_found', 'تسجيل من حلقة أخرى يرفض الطلب كله');
select is((select program from public.enrollments where id = 'e1000000-0000-0000-0000-000000000001'), 'hifz', 'ولم يتغير أحد');
select isnt(pg_temp.err($$select public.set_enrollments_program('c1000000-0000-0000-0000-00000000000a', array['e1000000-0000-0000-0000-000000000001']::uuid[], 'nope')$$),
  'no_error', 'برنامج ليس من برامج الحلقة مرفوض');

select is(public.set_enrollments_program('c1000000-0000-0000-0000-00000000000a',
  array['e1000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000002']::uuid[], 'arabic_reading'),
  '{"changed": 1, "skipped": 1}'::jsonb, 'يغيّر طالباً ويتخطى من برنامجه هو المختار');
select is((select program from public.enrollments where id = 'e1000000-0000-0000-0000-000000000001'), 'arabic_reading', 'البرنامج الجديد للطالب');
select ok(exists (select 1 from public.enrollment_program_periods p where p.enrollment_id = 'e1000000-0000-0000-0000-000000000001' and p.program = 'arabic_reading'),
  'ويُسجَّل في فترات برنامجه (spec/98)');
select is((select count(*)::int from audit.audit_log where action = 'enrollments_program_bulk'), 1, 'وملخصه في التدقيق');

select * from finish();
rollback;
