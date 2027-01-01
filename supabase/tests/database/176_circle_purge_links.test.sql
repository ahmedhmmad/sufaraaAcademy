-- إصلاح D233/D234: الحذف النهائي يمسح كل ما يشير إلى الحلقة، ولا يمس غيرها.
begin;
select plan(17);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'reason', v_detail::jsonb -> 'fields' ->> 0) end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.a', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة مكررة', 'course'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة بأجور', 'course'),
  ('c1000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-00000000000a', 'حلقة تبقى', 'hifz');
insert into public.enrollments (id, student_id, circle_id, start_date) values
  ('e5000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 5),
  ('e5000000-0000-0000-0000-000000000004', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000d', current_date - 5);

-- ما يشير إلى الدورة المحذوفة، ومثله لحلقة باقية
insert into public.enrollment_program_log (enrollment_id, student_id, circle_id, source)
select e.id, e.student_id, e.circle_id, (select (regexp_match(pg_get_constraintdef(k.oid), '''([a-z_]+)'''))[1] from pg_constraint k
   where k.conrelid = 'public.enrollment_program_log'::regclass and k.contype = 'c' and pg_get_constraintdef(k.oid) like '%source%' limit 1)
  from public.enrollments e;
insert into public.enrollment_state_log (enrollment_id, student_id, circle_id, center_id, from_state, to_state, source) values
  ('e5000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'registered', 'paused', 'manual');
insert into public.guardian_wa_queue (student_id, circle_id, center_id, work_date, due_at, kind) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date - 1, now(), 'daily'),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-00000000000a', current_date - 1, now(), 'monthly');
insert into public.circle_activities (circle_id, center_id, kind, title, date) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'trip', 'رحلة', current_date);
insert into public.transfer_requests (student_id, from_enrollment_id, from_circle_id, to_circle_id, center_id, to_center_id, reason, requested_by) values
  ('51000000-0000-0000-0000-000000000001', 'e5000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000d', 'c1000000-0000-0000-0000-00000000000a',
   'c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'نقل', 'a0000000-0000-0000-0000-000000000002');
insert into public.sync_rejections (op_id, user_id, center_id, circle_id, op_type, payload, error_code) values
  (gen_random_uuid(), 'a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000a', 'work', '{}', 'invalid_state');
set local session_replication_role = replica;
update public.circles set transferred_from = 'c1000000-0000-0000-0000-00000000000a' where id = 'c1000000-0000-0000-0000-00000000000d';
insert into public.finance_pay_settings (center_id, line_id, period, amount, currency, frequency, anchor, circle_id, updated_by) values
  ('c0000000-0000-0000-0000-00000000000a', gen_random_uuid(), date '2026-12-01', 10, 'EGP', 'monthly', date '2026-12-01', 'c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000001');
set local session_replication_role = origin;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select lives_ok($$select public.soft_delete_circles(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000b']::uuid[], 'مكررة')$$, 'تُحذف الدورتان حذفاً ناعماً');
select is(pg_temp.err($$select public.delete_circle('c1000000-0000-0000-0000-00000000000a')$$), 'invalid_state|circle_has_records', 'بلا تأكيد قسري لا تُحذف وسجلاتها مرتبطة بها');
select is(pg_temp.err($$select public.purge_deleted_circles(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000b']::uuid[])$$),
  'invalid_state|circle_has_pay_settings', 'ما له سجلات أجور لا يُحذف نهائياً');
reset role;
select is((select count(*)::int from public.circles where deleted_at is not null and center_id = 'c0000000-0000-0000-0000-00000000000a'), 2, 'والدفعة كلها أو لا شيء');

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.delete_circle('c1000000-0000-0000-0000-00000000000a', true)$$), 'forbidden|force_delete_admin_only', 'الحذف القسري لمدير النظام وحده');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.purge_deleted_circles(array['c1000000-0000-0000-0000-00000000000a']::uuid[]), '{"purged": 1}'::jsonb, 'تُحذف نهائياً مع كل ما يشير إليها');
reset role;
select is((select count(*)::int from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), 0, 'والدورة لم تعد موجودة');
select is((select count(*)::int from public.enrollment_program_log where enrollment_id = 'e5000000-0000-0000-0000-000000000001'), 0, 'ولا سجل برامجها');
select is((select count(*)::int from public.enrollment_state_log where enrollment_id = 'e5000000-0000-0000-0000-000000000001'), 0, 'ولا سجل حالاتها');
select is((select count(*)::int from public.transfer_requests where student_id = '51000000-0000-0000-0000-000000000001'), 0, 'ولا طلب النقل إليها');
select is((select count(*)::int from public.sync_rejections where circle_id is null and op_type = 'work' and user_id = 'a0000000-0000-0000-0000-000000000002'), 1, 'ومرفوض المزامنة يبقى بلا حلقة');

select ok((select deleted_at is null and active and transferred_from is null from public.circles where id = 'c1000000-0000-0000-0000-00000000000d'), 'الحلقة الأخرى باقية نشطة');
select is((select status from public.enrollments where id = 'e5000000-0000-0000-0000-000000000004'), 'active', 'وتسجيل الطالب فيها');
select is((select count(*)::int from public.guardian_wa_queue where circle_id = 'c1000000-0000-0000-0000-00000000000d'), 1, 'ورسائلها');
select ok((select count(*) > 0 from public.enrollment_program_log where circle_id = 'c1000000-0000-0000-0000-00000000000d'), 'وسجل برامجها');

-- حارس: كل مفتاح أجنبي يمنع الحذف يجب أن يذكره الحذف النهائي
select is((select coalesce(string_agg(distinct r.relname, ', '), '') from pg_constraint k join pg_class r on r.oid = k.conrelid
   where k.contype = 'f' and k.confdeltype in ('a', 'r') and k.confrelid = 'public.circles'::regclass
     and (select prosrc from pg_proc where oid = 'private.delete_circle(uuid,boolean)'::regprocedure) !~ ('\m' || r.relname || '\M')), '',
  'كل جدول يشير إلى الحلقة يعالجه الحذف النهائي');
select is((select coalesce(string_agg(distinct r.relname, ', '), '') from pg_constraint k join pg_class r on r.oid = k.conrelid
   where k.contype = 'f' and k.confdeltype in ('a', 'r')
     and k.confrelid in ('public.enrollments'::regclass, 'public.courses'::regclass, 'public.exams'::regclass, 'public.student_work'::regclass, 'public.monthly_reports'::regclass, 'public.student_attendance'::regclass)
     and (select prosrc from pg_proc where oid = 'private.delete_circle(uuid,boolean)'::regprocedure) !~ ('\m' || r.relname || '\M')), '',
  'وكل جدول يشير إلى ما يُحذف معها');

select * from finish();
rollback;
