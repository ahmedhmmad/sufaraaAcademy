-- D267 / spec/112: تقرير من لم يستخدم الموقع بالمسمّى الوظيفي.
begin;
select plan(10);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'no_error';
exception when others then return sqlerrm; end $$;
create function pg_temp.u(n int) returns uuid language sql immutable as $$
  select ('a0000000-0000-0000-0000-0000000002' || lpad(n::text, 2, '0'))::uuid
$$;
create function pg_temp.row(n int) returns jsonb language sql as $$
  select x from jsonb_array_elements(private.inactive_users_report(current_date - 6, current_date, null, null) -> 'users') x
   where x ->> 'user_id' = pg_temp.u(n)::text and x ->> 'role' <> 'center_supervisor'
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-0000000002aa', 'النور', 'IA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  (pg_temp.u(1), 'المدير', 'i.adm', 'staff'),
  (pg_temp.u(2), 'معلم عمل', 'i.t1', 'staff'),
  (pg_temp.u(3), 'معلم دخل فقط', 'i.t2', 'staff'),
  (pg_temp.u(4), 'معلم لم يدخل', 'i.t3', 'staff'),
  (pg_temp.u(5), 'معلم دخل قبل الفترة', 'i.t4', 'staff');
insert into public.profiles (id, full_name, username, account_kind, active) values (pg_temp.u(6), 'موقوف', 'i.off', 'staff', false);
insert into public.user_global_roles (user_id, role) values (pg_temp.u(1), 'admin');
insert into public.center_memberships (user_id, center_id, role)
  select pg_temp.u(n), 'c0000000-0000-0000-0000-0000000002aa', 'teacher' from generate_series(2, 6) n;
insert into public.center_memberships (user_id, center_id, role) values (pg_temp.u(2), 'c0000000-0000-0000-0000-0000000002aa', 'center_supervisor');
-- دخول وعمل داخل الفترة للمعلم 2؛ دخول فقط للمعلم 3؛ دخول قبل الفترة للمعلم 5
select audit.log_as(pg_temp.u(2), 'auth_login', 'auth', pg_temp.u(2)::text, null, null, '{}'::jsonb, null, null);
select audit.log_as(pg_temp.u(2), 'insert', 'student_work', 'x', null, null, '{}'::jsonb, null, null);
select audit.log_as(pg_temp.u(3), 'auth_login', 'auth', pg_temp.u(3)::text, null, null, '{}'::jsonb, null, null);
select audit.log_as(pg_temp.u(3), 'auth_logout', 'auth', pg_temp.u(3)::text, null, null, '{}'::jsonb, null, null);
insert into audit.audit_log (id, at, actor_id, action, entity_type, prev_hash, row_hash)
  select 900000001, now() - interval '30 days', pg_temp.u(5), 'auth_login', 'auth', 'x', 'x';

select pg_temp.login(pg_temp.u(2));
select is(pg_temp.err($$select private.inactive_users_report(null, null, null, null)$$), 'forbidden', 'المعلم لا يرى التقرير');
select pg_temp.login(pg_temp.u(1));
select is(pg_temp.row(2) ->> 'status', 'worked', 'من عمل في الفترة يظهر بحالة عمل (التقرير شامل)');
select is(pg_temp.row(3) ->> 'status', 'entered', 'دخل ولم يعمل (الخروج لا يُعدّ عملاً)');
select is(pg_temp.row(4) ->> 'status', 'never', 'لم يدخل');
select is(pg_temp.row(5) ->> 'status', 'never', 'دخوله قبل الفترة لا يُحسب فيها');
select ok(pg_temp.row(5) ->> 'last_login' is not null, 'آخر دخول يظهر ولو خارج الفترة');
select is((pg_temp.row(6) ->> 'active')::boolean, false, 'غير النشط يظهر بعلامة معطَّل');
select is(pg_temp.row(1) ->> 'title', 'مدير النظام', 'المسمّى من role_titles');
select is((select count(*)::int from jsonb_array_elements(private.inactive_users_report(current_date - 6, current_date, null, 'teacher') -> 'users') x where (x ->> 'user_id')::uuid in (select pg_temp.u(n) from generate_series(2, 6) n)), 5, 'كل المعلمين يظهرون حتى من عمل ومن عُطِّل');

select is((select count(*)::int from jsonb_array_elements(private.inactive_users_report(current_date - 6, current_date, null, null) -> 'users') x where x ->> 'user_id' = pg_temp.u(2)::text), 2, 'من له منصبان يظهر تحت كل مسمى كصفحة الطاقم');

select * from finish();
rollback;
