-- المرحلة 7أ: محرك الاعتماد العام (BR-4.1–4.3، AC-5.1 و5.3–5.7؛ والتزامن AC-5.2 في scripts/db-concurrency.sh)
begin;
select plan(37);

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
create function pg_temp.ver(p_i uuid) returns int language sql security definer as $$ select version from public.workflow_instances where id = p_i $$;
create function pg_temp.act(p_i uuid, p_step int, p_action text default 'approve', p_comment text default null) returns jsonb
language sql as $$
  select public.act_on_approval(p_i, p_step, pg_temp.ver(p_i), p_action, p_comment)
$$;
create function pg_temp.inst(p_e uuid) returns public.workflow_instances language sql security definer as $$
  select * from public.workflow_instances where entity_id = p_e order by created_at desc limit 1
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000008', 'مشرف عام', 'gen.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'secretary.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000008', 'general_supervisor'),
  ('a0000000-0000-0000-0000-000000000009', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');

-- ======================= التعريفات (workflows.manage) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.save_workflow_definition(null, 'request', 'x', '{}', 0, true, '[{"name":"خ","approver_permissions":["requests.approve:center"]}]')$$),
  'forbidden', 'إدارة التعريفات للمدير وحده');
select is(pg_temp.err($$select * from public.workflow_instances$$), 'permission denied for table workflow_instances', 'لا وصول مباشر إلى الجداول');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.save_workflow_definition(null, 'request', 'خاطئ', '{}', 0, true, '[{"name":"خ","approver_permissions":["no.such"]}]')$$),
  'validation_failed', 'صلاحية غير معروفة مرفوضة');
create temp table def on commit drop as
  select (public.save_workflow_definition(null, 'request', 'الطلبيات', '{}', 10, true,
    '[{"name":"مشرف المركز","approver_permissions":["requests.approve:center"],"scope":"entity_center"},
      {"name":"الإدارة","approver_permissions":["requests.approve:secretary","requests.approve:general"],"scope":"academy"}]') ->> 'id')::uuid as id;
select is(jsonb_array_length(public.list_workflow_definitions('request') -> 0 -> 'steps'), 2, 'تعريف بخطوتين');
reset role;

-- ======================= البدء (BR-4.1) =======================
select is(pg_temp.err($$select private.start_workflow('expense', gen_random_uuid(), 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003')$$),
  'invalid_state|no_workflow_definition', 'AC-5.7: لا تعريف ينطبق ← رفض، ولا اعتماد تلقائي');
select isnt(private.start_workflow('request', 'e0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003'),
  null, 'بدء مسار طلبية معلم');
select is(pg_temp.err($$select private.start_workflow('request', 'e0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003')$$),
  'invalid_state|workflow_in_progress', 'لا مساران جاريان للكيان نفسه');

-- ======================= الإجراء (BR-4.2) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(jsonb_array_length(public.my_pending_approvals()), 1, 'صندوق مشرف المركز: الطلبية في خطوته');
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 2)$$),
  'invalid_state|wrong_step', 'AC-5.3: تخطي خطوة مرفوض');
select is(pg_temp.err($$select public.act_on_approval((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 1, 99, 'approve', null)$$),
  'stale_version', 'نسخة قديمة مرفوضة');
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 1, 'reject', 'لا')$$),
  'validation_failed', 'الرفض يحتاج سبباً');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 1)$$), 'forbidden', 'مشرف مركز آخر لا يعتمد');
select is(jsonb_array_length(public.my_pending_approvals()), 0, 'ولا تظهر في صندوقه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 1)$$), 'forbidden', 'السكرتير لا يعتمد خطوة المركز (غير مُصعَّدة)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 1) ->> 'current_step', '2', 'مشرف المركز يعتمد الخطوة 1');
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 2)$$), 'forbidden|sod_same_actor', 'ولا يعتمد خطوة الإدارة (وقد اعتمد الخطوة 1)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 2) ->> 'status', 'approved', 'السكرتير يعتمد الخطوة 2: اعتُمد');
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id, 2)$$),
  'invalid_state|workflow_not_in_progress', 'لا إجراء بعد الاعتماد النهائي');
reset role;
select is((select count(*)::int from public.workflow_actions where instance_id = (pg_temp.inst('e0000000-0000-0000-0000-000000000001')).id), 2, 'سطر لكل خطوة');
select is(pg_temp.err($$update public.workflow_actions set comment = 'x'$$), 'invalid_state|append_only', 'سجل الإجراءات للإضافة فقط');

-- ======================= SoD-1 والتصعيد (BR-4.3، AC-5.1، AC-5.6) =======================
-- مشرف المركز صاحب الطلب، ولا مشرف آخر في مركزه ← الخطوة 1 مُصعَّدة للمشرف العام
select private.start_workflow('request', 'e0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000002');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000002')).id, 1)$$), 'forbidden|sod_requester', 'SoD-1: صاحب الطلب لا يعتمده');
select is((public.get_workflow('request', 'e0000000-0000-0000-0000-000000000002') -> 'steps' -> 0 ->> 'escalated')::boolean, true, 'وصاحبه يرى الخطوة مُصعَّدة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is((public.my_pending_approvals() -> 0 ->> 'escalated')::boolean, true, 'صندوق المشرف العام: الطلبية بعلامة «مُصعَّد»');
select is((pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000002')).id, 1) ->> 'escalated')::boolean, true, 'المشرف العام يعتمد الخطوة المصعَّدة');
select is(pg_temp.err($$select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000002')).id, 2)$$), 'forbidden|sod_same_actor',
  'SoD-2 (D27): لا يعتمد الخطوة 2 بعد الخطوة 1');
select is(jsonb_array_length(public.my_pending_approvals()), 0, 'ولا تظهر في صندوقه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000002')).id, 2) ->> 'status', 'approved', 'السكرتير يكمل الخطوة 2');
reset role;
select is((select escalated from public.workflow_actions where instance_id = (pg_temp.inst('e0000000-0000-0000-0000-000000000002')).id and step_no = 1), true,
  'سجل الخطوة 1 معلَّم بالتصعيد');

-- ======================= الإعادة للتعديل (AC-5.5) وتعديل التعريف أثناء الجاري (AC-5.4) =======================
select private.start_workflow('request', 'e0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000003')).id, 1);
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000003')).id, 2, 'return', 'أضف الأسعار') ->> 'status', 'returned', 'الإدارة تعيد للتعديل');
reset role;
select is((pg_temp.inst('e0000000-0000-0000-0000-000000000003')).cycle, 2, 'cycle+1');
select is((pg_temp.inst('e0000000-0000-0000-0000-000000000003')).current_step::int, 1, 'والبدء من الخطوة 1');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.save_workflow_definition((select id from def), 'request', 'الطلبيات', '{}', 10, true,
  '[{"name":"الإدارة وحدها","approver_permissions":["requests.approve:secretary"]}]');
reset role;
select private.start_workflow('request', 'e0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003');
select is((pg_temp.inst('e0000000-0000-0000-0000-000000000003')).status, 'in_progress', 'إعادة الإرسال تستأنف المسار نفسه');
select is(jsonb_array_length((pg_temp.inst('e0000000-0000-0000-0000-000000000003')).definition_snapshot -> 'steps'), 2,
  'AC-5.4: الجاري يكمل بلقطته القديمة (خطوتان) رغم تعديل التعريف');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000003')).id, 1) ->> 'status', 'in_progress', 'الدورة الثانية: مشرف المركز يعتمد مجدداً');
reset role;
select private.start_workflow('request', 'e0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003');
select is(jsonb_array_length((pg_temp.inst('e0000000-0000-0000-0000-000000000004')).definition_snapshot -> 'steps'), 1, 'والجديد يأخذ التعريف الجديد');

-- ======================= إعداد الخطوة يسمح بالشخص نفسه (D27) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.save_workflow_definition((select id from def), 'request', 'الطلبيات', '{}', 10, true,
  '[{"name":"مشرف المركز","approver_permissions":["requests.approve:center"],"scope":"entity_center"},
    {"name":"الإدارة","approver_permissions":["requests.approve:general"],"allow_same_actor_as_previous":true}]');
reset role;
select private.start_workflow('request', 'e0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000002');
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000005')).id, 1);
select is(pg_temp.act((pg_temp.inst('e0000000-0000-0000-0000-000000000005')).id, 2) ->> 'status', 'approved', 'بالإعداد: المشرف العام يعتمد الخطوتين');
reset role;

-- ======================= الرؤية =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.get_workflow('request', 'e0000000-0000-0000-0000-000000000001')$$), 'forbidden', 'غير المعني لا يرى المسار');

select * from finish();
rollback;
