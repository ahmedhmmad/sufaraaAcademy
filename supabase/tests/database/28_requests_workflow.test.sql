-- المرحلة 7ب/7ج: الطلبيات عبر محرك الاعتماد (D83، D84): المسودة، والمسار الافتراضي بخطوتين، والتعديل، والتنفيذ، وتحويل القائم
begin;
select plan(40);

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
create function pg_temp.st(p uuid) returns text language sql security definer as $$ select status from public.requests where id = p $$;
create function pg_temp.flow_off() returns void language sql as $$ select set_config('sufaraa.request_flow', 'off', true) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000008', 'مشرف عام', 'gen.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'secretary.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000008', 'general_supervisor'),
  ('a0000000-0000-0000-0000-000000000009', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- ======================= تحويل القائم (D83-4) =======================
select is((select count(*)::int from public.workflow_definitions where entity_type = 'request' and active), 1, 'المسار الافتراضي للطلبيات موجود');
select is((select array_agg(step_no::int || ':' || array_length(approver_permissions, 1) order by step_no) from public.workflow_steps s
            join public.workflow_definitions d on d.id = s.definition_id where d.entity_type = 'request'), array['1:1', '2:3'],
  'D83: خطوتان؛ الثانية للسكرتير أو المشرف العام أو المدير (D84)');

-- ======================= المسودة ثم الإرسال =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table t on commit drop as
  select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'مصاحف', null, null, 'normal', '[{"name": "مصحف", "quantity": 5, "unit_price": 10}]', false) ->> 'id')::uuid as id;
select is(pg_temp.st((select id from t)), 'draft', 'الحفظ مسودةً بلا إرسال');
select matches((select number from public.requests where id = (select id from t)), '^REQ-\d{4}-\d{6}$', 'BR-5.3: الرقم بستة أرقام');
select is(jsonb_array_length(public.my_pending_approvals()), 0, 'المسودة لا مسار لها');
select is(public.save_request((select id from t), 'مصاحف وحوامل', null, null, '[{"name": "مصحف", "quantity": 6, "unit_price": 10}]') ->> 'status', 'draft', 'تعديل المسودة');
select is(public.save_request((select id from t), 'مصاحف وحوامل', null, null, '[{"name": "مصحف", "quantity": 6, "unit_price": 10}]', true) ->> 'status', 'in_review', 'ثم إرسالها');
reset role;
select pg_temp.flow_off();
select is(pg_temp.err($$update public.requests set title = 'تغيير' where id = (select id from t)$$), 'invalid_state|request_not_editable', 'AC-7.2: لا تعديل قيد المراجعة (حتى مباشرة)');
set local role authenticated;
select is(pg_temp.err($$select public.save_request((select id from t), 'x x', null, null, '[{"name": "مصحف", "quantity": 1}]')$$), 'invalid_state|request_not_editable', 'ولا عبر الدالة');
select is(pg_temp.err($$select public.decide_request((select id from t), 'approved')$$), 'forbidden|sod_requester', 'SoD-1: صاحب الطلب لا يعتمده');
reset role;

-- ======================= الخطوة 1: مشرف المركز، والخطوة 2: الإدارة =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(pg_temp.err($$select public.decide_request((select id from t), 'approved')$$), 'forbidden', 'السكرتير لا يعتمد خطوة المركز');
select is(pg_temp.err($$select public.review_update_items((select id from t), '[]')$$), 'forbidden', 'ولا يعدّل البنود قبل خطوته');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.review_update_items((select id from t), '[]')$$), 'no_error', 'D89: مشرف المركز يعدّل البنود في خطوته');
select is(public.decide_request((select id from t), 'approved') -> 'workflow' ->> 'current_step', '2', 'مشرف المركز يعتمد الخطوة 1');
select is(public.request_progress(array[(select id from t)]) -> (select id from t)::text ->> 'step_name', 'الإدارة', 'D86: القائمة تعرف أنها في خطوة الإدارة');
select is((public.request_progress(array[(select id from t)]) -> (select id from t)::text ->> 'current_step')::int, 2, 'الخطوة 2 من 2');
select is(pg_temp.st((select id from t)), 'in_review', 'والطلبية ما زالت قيد المراجعة');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.my_pending_approvals('request') -> 0 -> 'entity' ->> 'title'), 'مصاحف وحوامل', 'D84: الطلبية في صندوق المدير');
select public.review_update_items((select id from t), jsonb_build_array(jsonb_build_object('id',
  (select id from public.request_items where request_id = (select id from t)), 'approved_quantity', 4, 'approved_unit_price', 10)));
select is(public.decide_request((select id from t), 'approved') ->> 'status', 'approved', 'المدير يعتمد خطوة الإدارة: معتمدة');
select is((select approved_total from public.requests where id = (select id from t)), 40.00::numeric(14,2), 'والمجموع المعتمد من البنود المعدَّلة');
select is((select array_agg(action order by action) from public.request_events where request_id = (select id from t)),
  array['approved', 'created', 'edited', 'edited', 'edited', 'step_approved', 'submitted'], 'سجل الأحداث كامل');
select is((select a ->> 'actor_name' from jsonb_array_elements(public.get_workflow('request', (select id from t)) -> 'actions') a where a ->> 'step_no' = '2'), 'مدير', 'المسار يعرض من اعتمد');
select is((select a ->> 'actor_title' from jsonb_array_elements(public.get_workflow('request', (select id from t)) -> 'actions') a where a ->> 'step_no' = '2'),
  'مدير الأكاديمية', 'D88: كل إجراء يحمل صفة صاحبه للطباعة');
reset role;

-- ======================= التنفيذ =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.start_request_execution((select id from t))$$), 'forbidden', 'مشرف المركز لا ينفّذ');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(public.start_request_execution((select id from t)) ->> 'status', 'in_execution', 'السكرتير يبدأ التنفيذ');
select is(public.mark_request_fulfilled((select id from t)) ->> 'status', 'done', 'ثم «تم التنفيذ»');
reset role;

-- ======================= الإعادة والإلغاء =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table t2 on commit drop as
  select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'أقلام', null, null, 'normal', '[{"name": "قلم", "quantity": 3}]') ->> 'id')::uuid as id;
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.decide_request((select id from t2), 'returned', 'حدد النوع') ->> 'status', 'returned', 'الإعادة للتعديل');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.resubmit_request((select id from t2), 'أقلام رصاص', null, null, '[{"name": "قلم رصاص", "quantity": 3}]') ->> 'status', 'in_review', 'إعادة التقديم بعد التعديل');
select is((public.get_workflow('request', (select id from t2)) ->> 'cycle')::int, 2, 'في دورة ثانية من الخطوة 1');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.decide_request((select id from t2), 'returned', 'لا حاجة الآن');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.cancel_request((select id from t2)) ->> 'status', 'cancelled', 'صاحب الطلب يلغي المُعادة');
reset role;
select is((select status from public.workflow_instances where entity_id = (select id from t2)), 'cancelled', 'ومسارها يُلغى');

-- ======================= D89: تعديل البنود في خطوة المركز، والإعادة للخطوة السابقة =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table t4 on commit drop as
  select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'كراسٍ', null, null, 'normal', '[{"name": "كرسي", "quantity": 10, "unit_price": 50}, {"name": "طاولة", "quantity": 2}]') ->> 'id')::uuid as id;
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.decide_request((select id from t4), 'returned_prev', 'لا خطوة قبلي')$$), 'invalid_state|no_previous_step', 'الخطوة الأولى لا تُعاد لخطوة سابقة');
select public.review_update_items((select id from t4), (select jsonb_agg(jsonb_build_object('id', id, 'approved_quantity', case when name = 'كرسي' then 8 else 0 end))
  from public.request_items where request_id = (select id from t4)));
select is((select approved_quantity from public.request_items where request_id = (select id from t4) and name = 'كرسي'), 8.00::numeric(10,2), 'مشرف المركز يغيّر العدد');
select public.decide_request((select id from t4), 'approved');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(public.decide_request((select id from t4), 'returned_prev', 'راجع عدد الكراسي') -> 'workflow' ->> 'current_step', '1', 'الإدارة تعيدها لمشرف المركز');
reset role;
select is((select status from public.requests where id = (select id from t4)), 'in_review', 'وتبقى قيد الاعتماد (لا تعود لصاحبها)');
select is((select approved_quantity from public.request_items where request_id = (select id from t4) and name = 'كرسي'), 8.00::numeric(10,2), 'وتعديلات البنود محفوظة');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.decide_request((select id from t4), 'approved') -> 'workflow' ->> 'current_step', '2', 'مشرف المركز يعتمد من جديد');
reset role;

-- ======================= مركز بلا مشرف: تصعيد الخطوة 1 =======================
delete from public.center_memberships where user_id = 'a0000000-0000-0000-0000-000000000002';
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table t3 on commit drop as
  select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'سبورة', null, null, 'normal', '[{"name": "سبورة", "quantity": 1}]') ->> 'id')::uuid as id;
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select is((public.decide_request((select id from t3), 'approved') -> 'workflow' ->> 'escalated')::boolean, true, 'بلا مشرف مركز: المشرف العام يعتمد الخطوة 1 بالتصعيد');
select is(pg_temp.err($$select public.decide_request((select id from t3), 'approved')$$), 'forbidden|sod_same_actor', 'ولا يعتمد الخطوة 2 بعدها (D27)');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(public.decide_request((select id from t3), 'approved') ->> 'status', 'approved', 'والسكرتير يكمل');
reset role;

select * from finish();
rollback;
