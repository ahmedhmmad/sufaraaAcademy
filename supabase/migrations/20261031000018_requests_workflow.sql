-- المرحلة 7ج و7ب (spec/20، D83، D84): حالات الطلبية حسب spec/02، والرقم بستة أرقام للجديدة، وربط الطلبيات بمحرك الاعتماد.
-- المسار الافتراضي (D83): (1) مشرف المركز ← (2) الإدارة: السكرتير أو المشرف العام أو المدير (D84).
-- الطلبيات القائمة (D83-4): تُحوَّل حالاتها بلا فقد، والجارية تكمل بمسار من خطوة واحدة (الإدارة) كما بدأت.
-- واجهات D67 تبقى بأسمائها (create_request، decide_request، review_update_items، resubmit_request، mark_request_fulfilled)
-- وتعمل الآن عبر المحرك.

-- ---------------------------------------------------------------- 7ج: الحالات
alter table public.requests drop constraint requests_status_check;
update public.requests set status = 'in_review' where status in ('submitted', 'under_review');
update public.requests set status = 'done' where status = 'fulfilled';
alter table public.requests add constraint requests_status_check
  check (status in ('draft', 'in_review', 'returned', 'approved', 'rejected', 'in_execution', 'done', 'closed', 'cancelled'));
alter table public.requests alter column status set default 'draft';

alter table public.request_events drop constraint request_events_action_check;
alter table public.request_events add constraint request_events_action_check
  check (action in ('created', 'submitted', 'edited', 'step_approved', 'returned', 'resubmitted', 'approved', 'rejected',
                    'execution_started', 'fulfilled', 'cancelled'));

-- التعديل في draft و returned فقط (spec/02 trg_request_editable، AC-7.2). تعديل الإدارة للبنود المعتمدة
-- (approved_*) في خطوة تسمح بالتعديل يمر من review_update_items، وتغيير الحالة من دوال المسار.
create function private.request_editable() returns trigger
language plpgsql set search_path = ''
as $$
declare v_status text;
begin
  if current_setting('sufaraa.request_flow', true) = 'on' then
    return coalesce(new, old);
  end if;
  if tg_table_name = 'requests' then
    v_status := old.status;
  else
    select status into v_status from public.requests where id = coalesce(new.request_id, old.request_id);
  end if;
  if v_status not in ('draft', 'returned') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_editable'));
  end if;
  return coalesce(new, old);
end
$$;
revoke all on function private.request_editable() from public, anon, authenticated;
create trigger trg_request_editable before update on public.requests for each row execute function private.request_editable();
create trigger trg_request_editable before insert or update or delete on public.request_items for each row execute function private.request_editable();

-- دوال المسار وحدها تغيّر الحالة والبنود المعتمدة (تضبط هذا المتغير محلياً في معاملتها)
create function private.request_flow_on() returns void
language sql set search_path = ''
as $$ select set_config('sufaraa.request_flow', 'on', true) $$;
revoke all on function private.request_flow_on() from public, anon, authenticated;

-- ---------------------------------------------------------------- 7ب: المسار الافتراضي والمسارات الجارية
insert into public.workflow_definitions (id, entity_type, name, priority) values
  ('7f000000-0000-4000-8000-000000000001', 'request', 'الطلبيات: مشرف المركز ثم الإدارة', 0);
insert into public.workflow_steps (definition_id, step_no, name, approver_permissions, scope, can_edit) values
  ('7f000000-0000-4000-8000-000000000001', 1, 'مشرف المركز', '{requests.approve:center}', 'entity_center', false),
  ('7f000000-0000-4000-8000-000000000001', 2, 'الإدارة', '{requests.approve:secretary,requests.approve:general,requests.approve:admin}', 'academy', true);

insert into public.workflow_instances (entity_type, entity_id, center_id, requester_id, definition_id, definition_snapshot)
select 'request', r.id, r.center_id, r.requester_id, null,
       '{"name": "الطلبيات القائمة قبل المرحلة 7 (مستوى واحد، D83)", "version": 0, "steps": [{"step_no": 1, "name": "الإدارة",
         "approver_permissions": ["requests.approve:secretary", "requests.approve:general", "requests.approve:admin"],
         "scope": "academy", "can_edit": true, "sla_hours": null, "allow_same_actor_as_previous": false}]}'::jsonb
  from public.requests r where r.status = 'in_review';

-- ---------------------------------------------------------------- خطافات المحرك لنوع request
create or replace function private.workflow_entity_visible(p_entity_type text, p_entity_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'request' then exists (select 1 from public.requests r where r.id = p_entity_id and private.can_see_request(r.center_id, r.requester_id))
    else false end
$$;

create or replace function private.workflow_entity_label(p_entity_type text, p_entity_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'request' then (select jsonb_build_object('number', r.number, 'title', r.title, 'center', c.name, 'priority', r.priority,
                                                  'estimated_total', r.estimated_total, 'requester', p.full_name)
                           from public.requests r join public.centers c on c.id = r.center_id left join public.profiles p on p.id = r.requester_id
                          where r.id = p_entity_id)
    else '{}'::jsonb end
$$;

create or replace function private.workflow_outcome(p_entity_type text, p_entity_id uuid, p_outcome text, p_actor uuid, p_comment text) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_total numeric(14, 2);
begin
  if p_entity_type <> 'request' then return; end if;
  perform private.request_flow_on();
  if p_outcome = 'approved' then
    update public.request_items set approved_quantity = quantity where request_id = p_entity_id and approved_quantity is null;
    select case when bool_or(coalesce(approved_unit_price, unit_price) is not null)
                then sum(approved_quantity * coalesce(approved_unit_price, unit_price)) end into v_total
      from public.request_items where request_id = p_entity_id;
  end if;
  update public.requests set status = p_outcome, decision_note = nullif(btrim(p_comment), ''), decided_by = p_actor, decided_at = now(),
         approved_total = case when p_outcome = 'approved' then v_total end
   where id = p_entity_id;
end
$$;
revoke all on function private.workflow_entity_visible(text, uuid), private.workflow_entity_label(text, uuid),
  private.workflow_outcome(text, uuid, text, uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- الإرسال
create function private.submit_request_internal(r public.requests, p_event text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_currency text;
begin
  select currency into v_currency from public.centers where id = r.center_id;
  perform private.start_workflow('request', r.id, r.center_id, r.requester_id, r.estimated_total, v_currency);
  perform private.request_flow_on();
  update public.requests set status = 'in_review', decision_note = null, decided_by = null, decided_at = null where id = r.id returning * into r;
  insert into public.request_events (request_id, actor_id, action) values (r.id, (select auth.uid()), p_event);
  return to_jsonb(r);
end
$$;
revoke all on function private.submit_request_internal(public.requests, text) from public, anon, authenticated;

-- صاحب الطلب أو مشرف مركزه يعدّل المسودة أو المُعادة
create function private.can_edit_request(r public.requests) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (r.requester_id = (select auth.uid())
    or exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor' and m.center_id = r.center_id))
$$;
revoke all on function private.can_edit_request(public.requests) from public, anon, authenticated;

drop function public.create_request(uuid, text, text, date, text, jsonb);
drop function private.create_request(uuid, text, text, date, text, jsonb);
create function private.create_request(p_center uuid, p_title text, p_justification text, p_needed_by date, p_priority text, p_items jsonb,
                                       p_submit boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  v_actor uuid := (select auth.uid());
  v_year smallint := extract(year from current_date)::smallint;
  v_seq int;
  v_total numeric;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
  if not (private.is_mgmt() or exists (select 1 from public.center_memberships m where m.user_id = v_actor and m.active and m.center_id = p_center)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create'));
  end if;
  -- BR-5.3: تسلسل سنوي بلا فجوات؛ الجديدة بستة أرقام والقائمة كما هي (D84)
  perform pg_advisory_xact_lock(hashtext('requests:' || v_year));
  select coalesce(max(seq), 0) + 1 into v_seq from public.requests where req_year = v_year;
  begin
    insert into public.requests (req_year, seq, number, center_id, requester_id, title, justification, needed_by, priority, status)
    values (v_year, v_seq, 'REQ-' || v_year || '-' || lpad(v_seq::text, 6, '0'), p_center, v_actor, btrim(p_title), nullif(btrim(p_justification), ''),
            p_needed_by, coalesce(p_priority, 'normal'), 'draft')
    returning * into r;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'priority')));
  end;
  v_total := private.insert_request_items(r.id, p_items);
  update public.requests set estimated_total = v_total where id = r.id returning * into r;
  insert into public.request_events (request_id, actor_id, action) values (r.id, v_actor, 'created');
  if coalesce(p_submit, true) then
    return private.submit_request_internal(r, 'submitted');
  end if;
  return to_jsonb(r);
end
$$;

-- حفظ المسودة أو المُعادة، وإرسالها اختيارياً (p_submit)
create or replace function private.resubmit_request(p_id uuid, p_title text, p_justification text, p_needed_by date, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$ begin return private.save_request(p_id, p_title, p_justification, p_needed_by, p_items, true); end $$;

create function private.save_request(p_id uuid, p_title text, p_justification text, p_needed_by date, p_items jsonb, p_submit boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  v_total numeric;
  v_was text;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_edit_request(r) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create')); end if;
  if r.status not in ('draft', 'returned') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_editable')); end if;
  v_was := r.status;
  delete from public.request_items where request_id = p_id;
  v_total := private.insert_request_items(p_id, p_items);
  update public.requests set title = btrim(p_title), justification = nullif(btrim(p_justification), ''), needed_by = p_needed_by, estimated_total = v_total
   where id = p_id returning * into r;
  if coalesce(p_submit, true) then
    return private.submit_request_internal(r, case when v_was = 'returned' then 'resubmitted' else 'submitted' end);
  end if;
  insert into public.request_events (request_id, actor_id, action) values (p_id, (select auth.uid()), 'edited');
  return to_jsonb(r);
end
$$;

create function private.cancel_request(p_id uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.requests;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_edit_request(r) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create')); end if;
  if r.status not in ('draft', 'returned') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_editable')); end if;
  perform private.request_flow_on();
  update public.workflow_instances set status = 'cancelled', version = version + 1, updated_at = now()
   where entity_type = 'request' and entity_id = p_id and status = 'returned';
  update public.requests set status = 'cancelled' where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action, note) values (p_id, (select auth.uid()), 'cancelled', nullif(btrim(p_note), ''));
  return to_jsonb(r);
end
$$;

-- ---------------------------------------------------------------- القرار عبر المحرك
create or replace function private.decide_request(p_id uuid, p_decision text, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  i public.workflow_instances;
  v_res jsonb;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_decision not in ('approved', 'rejected', 'returned') then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('decision'))); end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'in_review' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_in_inbox')); end if;
  select * into i from public.workflow_instances where entity_type = 'request' and entity_id = p_id and status = 'in_progress';
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_in_inbox')); end if;
  v_res := private.act_on_approval(i.id, i.current_step, i.version,
             case p_decision when 'approved' then 'approve' when 'rejected' then 'reject' else 'return' end, p_note);
  insert into public.request_events (request_id, actor_id, action, note)
  values (p_id, (select auth.uid()), case when p_decision = 'approved' and v_res ->> 'status' = 'in_progress' then 'step_approved' else p_decision end,
          nullif(btrim(p_note), ''));
  select * into r from public.requests where id = p_id;
  return to_jsonb(r) || jsonb_build_object('workflow', v_res);
end
$$;

-- تعديل البنود المعتمدة: لمن يتصرف في الخطوة الحالية إن سمحت الخطوة بالتعديل (can_edit)
create or replace function private.review_update_items(p_id uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  i public.workflow_instances;
  v_item jsonb;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'in_review' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_in_inbox')); end if;
  select * into i from public.workflow_instances where entity_type = 'request' and entity_id = p_id and status = 'in_progress';
  if not found or private.workflow_actor_mode(i, (select auth.uid()), (select auth.jwt() ->> 'aal')) is null
     or not coalesce((private.workflow_current_step(i) ->> 'can_edit')::boolean, false) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.review'));
  end if;
  perform private.request_flow_on();
  for v_item in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    update public.request_items set
      approved_quantity = (v_item ->> 'approved_quantity')::numeric,
      approved_unit_price = nullif(v_item ->> 'approved_unit_price', '')::numeric,
      approved_note = nullif(btrim(v_item ->> 'approved_note'), '')
    where id = (v_item ->> 'id')::uuid and request_id = p_id;
  end loop;
  insert into public.request_events (request_id, actor_id, action) values (p_id, (select auth.uid()), 'edited');
  return to_jsonb(r);
end
$$;

-- ---------------------------------------------------------------- التنفيذ (requests.execute، والإدارة كما في D67)
create function private.can_execute_request() returns boolean
language sql stable security definer set search_path = ''
as $$ select private.is_mgmt() or private.has_permission('requests.execute', null) $$;
revoke all on function private.can_execute_request() from public, anon, authenticated;

create function private.start_request_execution(p_id uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.requests;
begin
  if not private.can_execute_request() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.execute')); end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_approved')); end if;
  perform private.request_flow_on();
  update public.requests set status = 'in_execution' where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action, note) values (p_id, (select auth.uid()), 'execution_started', nullif(btrim(p_note), ''));
  return to_jsonb(r);
end
$$;

create or replace function private.mark_request_fulfilled(p_id uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.requests;
begin
  if not private.can_execute_request() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.execute')); end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status not in ('approved', 'in_execution') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_approved')); end if;
  perform private.request_flow_on();
  update public.requests set status = 'done' where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action, note) values (p_id, (select auth.uid()), 'fulfilled', nullif(btrim(p_note), ''));
  return to_jsonb(r);
end
$$;

revoke all on function private.create_request(uuid, text, text, date, text, jsonb, boolean), private.save_request(uuid, text, text, date, jsonb, boolean),
  private.cancel_request(uuid, text), private.start_request_execution(uuid, text) from public, anon;
grant execute on function private.create_request(uuid, text, text, date, text, jsonb, boolean), private.save_request(uuid, text, text, date, jsonb, boolean),
  private.cancel_request(uuid, text), private.start_request_execution(uuid, text) to authenticated;

create function public.create_request(p_center uuid, p_title text, p_justification text default null, p_needed_by date default null,
                                      p_priority text default 'normal', p_items jsonb default null, p_submit boolean default true) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.create_request(p_center, p_title, p_justification, p_needed_by, p_priority, p_items, p_submit) $$;
create function public.save_request(p_id uuid, p_title text, p_justification text default null, p_needed_by date default null,
                                    p_items jsonb default null, p_submit boolean default false) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.save_request(p_id, p_title, p_justification, p_needed_by, p_items, p_submit) $$;
create function public.cancel_request(p_id uuid, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.cancel_request(p_id, p_note) $$;
create function public.start_request_execution(p_id uuid, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.start_request_execution(p_id, p_note) $$;
revoke all on function public.create_request(uuid, text, text, date, text, jsonb, boolean), public.save_request(uuid, text, text, date, jsonb, boolean),
  public.cancel_request(uuid, text), public.start_request_execution(uuid, text) from public, anon;
grant execute on function public.create_request(uuid, text, text, date, text, jsonb, boolean), public.save_request(uuid, text, text, date, jsonb, boolean),
  public.cancel_request(uuid, text), public.start_request_execution(uuid, text) to authenticated;
