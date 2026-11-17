-- D110-ب: «القسم» في الطلبية يوصلها إلى رئيس القسم المعني فقط (رؤية واعتماداً)، وطلبية بلا قسم لا تصله.
begin;
select plan(8);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000002', 'رئيس التحفيظ', 'head.hifz', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مدير الدورات', 'head.course', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم', 'teacher.a', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
-- مسار للطلبيات بخطوة واحدة: رئيس القسم
update public.workflow_definitions set active = false where entity_type = 'request';
insert into public.workflow_definitions (id, entity_type, name, priority, active) values
  ('d0000000-0000-0000-0000-000000000001', 'request', 'طلبيات القسم', 100, true);
insert into public.workflow_steps (definition_id, step_no, name, approver_permissions, scope) values
  ('d0000000-0000-0000-0000-000000000001', 1, 'رئيس القسم', array['requests.approve:department'], 'academy');

select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
create temp table r1 as select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'مصاحف للحلقة', null, null, 'normal',
  '[{"name": "مصحف", "quantity": 5}]', false) ->> 'id')::uuid as id;
select public.set_request_department((select id from r1), 'hifz');
select public.save_request((select id from r1), 'مصاحف للحلقة', null, null, '[{"name": "مصحف", "quantity": 5}]', true);
reset role;
select is((select department from public.requests where id = (select id from r1)), 'hifz', 'الطلبية تحمل قسمها');
select is((select status from public.requests where id = (select id from r1)), 'in_review', 'وأُرسلت إلى المسار');

-- رئيس التحفيظ يراها ويجدها في صندوقه
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((select count(*)::int from public.requests), 1, 'رئيس التحفيظ يرى طلبية قسمه');
select is(jsonb_array_length(public.my_pending_approvals('request')), 1, 'وتصل إلى صندوق اعتماده');
reset role;

-- مدير الدورات لا يراها ولا تصله
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((select count(*)::int from public.requests), 0, 'مدير الدورات لا يرى طلبية التحفيظ');
select is(jsonb_array_length(public.my_pending_approvals('request')), 0, 'ولا تصل إليه');
reset role;

-- لقطة المسار تحمل القسم، وقسم غير معروف مرفوض
select is((select definition_snapshot -> 'steps' -> 0 ->> 'department' from public.workflow_instances where entity_id = (select id from r1)), 'hifz', 'لقطة المسار تحمل القسم');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select throws_ok(format($f$select public.set_request_department(%L, 'other')$f$, (select id from r1)), 'P0001', 'invalid_state', 'لا يتغير قسم طلبية أُرسلت');

select * from finish();
rollback;
