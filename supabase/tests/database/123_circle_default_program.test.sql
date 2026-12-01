-- spec/99 ب: البرنامج الافتراضي لحلقة التحفيظ يأخذه الطالب المسجَّل بلا برنامج، ويضبطه من يدير الحلقات فقط، مع التدقيق
begin;
select plan(7);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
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
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب أ', 'student.one', 'student', true),
  ('a0000000-0000-0000-0000-000000000008', 'طالب ب', 'student.two', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed');

-- بلا افتراضي: «تحفيظ» كما كان
insert into public.enrollments (student_id, circle_id, start_date) values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date);
select is((select program from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), 'hifz', 'بلا افتراضي: تحفيظ');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select isnt(pg_temp.err($$select public.set_circle_default_program('c1000000-0000-0000-0000-00000000000a', 'arabic_reading')$$), 'no_error', 'المعلم لا يضبط الافتراضي');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select isnt(pg_temp.err($$select public.set_circle_default_program('c1000000-0000-0000-0000-00000000000a', 'nope')$$), 'no_error', 'برنامج ليس من برامج الحلقة يُرفض');
select is(pg_temp.err($$select public.set_circle_default_program('c1000000-0000-0000-0000-00000000000a', 'arabic_reading')$$), 'no_error', 'الإدارة تضبط الافتراضي');
select is((select count(*)::int from audit.audit_log where action = 'circle_default_program_set' and entity_id = 'c1000000-0000-0000-0000-00000000000a'), 1, 'يُسجَّل في التدقيق');
reset request.jwt.claims;

-- طالب جديد بلا برنامج (كالمزامنة) يأخذ الافتراضي، والطالب القائم لا يتغير
insert into public.enrollments (student_id, circle_id, start_date) values ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date);
select is((select program from public.enrollments where student_id = '51000000-0000-0000-0000-000000000002'), 'arabic_reading', 'الطالب الجديد يأخذ افتراضي الحلقة');
select is((select program from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), 'hifz', 'الطالب القائم كما هو');

select * from finish();
rollback;
