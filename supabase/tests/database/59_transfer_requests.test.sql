-- D130 (spec/49): المعلم يطلب نقل طالب من حلقاته داخل مركزه، ويعتمده مشرف المركز فيُنقل
begin;
select plan(11);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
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

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', true);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'tch.a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'tch.b', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب', 'student.one', 'student', true);
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة 1', 'hifz', 'mixed', array['hifz']),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة 2', 'hifz', 'mixed', array['hifz', 'arabic_reading']),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000b', 'حلقة في مركز آخر', 'hifz', 'mixed', array['hifz']);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.students (id, profile_id, home_center_id) values ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a');
insert into public.enrollments (id, student_id, circle_id, program, start_date) values
  ('e0000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 10);

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.transfer_student('51000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b')$$), 'forbidden', 'المعلم لا ينقل مباشرة');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', null, 'إلى حلقته نفسها')$$), 'conflict|already_enrolled', 'ولا يطلب إلى الحلقة نفسها (وإلى مركز آخر صار جائزاً، D154)');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', 'arabic_reading', 'يحتاج القراءة أولاً')$$), 'no_error', 'معلم الحلقة يطلب النقل');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', null, 'مرة ثانية')$$), 'conflict|transfer_request_pending', 'طلب واحد قائم للطالب');
create temp table tid as select id from public.transfer_requests;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(pg_temp.err($$select public.request_student_transfer('e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', null, 'ليس طالبي')$$), 'forbidden|not_your_circle', 'معلم آخر لا يطلب لطالب ليس في حلقته');
select is(pg_temp.err($$select public.decide_transfer_request((select id from tid), true)$$), 'forbidden', 'ولا يعتمد إلا مشرف المركز');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is((select count(*)::int from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = 'transfer'), 1, 'الطلب في «بانتظار إجرائي» للمشرف');
select is(pg_temp.err($$select public.decide_transfer_request((select id from public.transfer_requests limit 1), true)$$), 'no_error', 'المشرف يعتمد');
reset role;
select is((select status from public.enrollments where id = 'e0000000-0000-0000-0000-000000000001'), 'transferred', 'التسجيل القديم «منقول»');
select is((select program from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and circle_id = 'c1000000-0000-0000-0000-00000000000b' and status = 'active'), 'arabic_reading', 'والجديد بالبرنامج المطلوب');
select is((select status from public.transfer_requests limit 1), 'approved', 'والطلب معتمد');

select * from finish();
rollback;
