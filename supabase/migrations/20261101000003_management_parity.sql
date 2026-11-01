-- D87: المدير والمشرف العام والسكرتير العام **بصلاحيات متساوية في كل النظام** (بطلب المالك).
-- الصلاحيات نفسها في 20261101000002 (مولَّدة من permissions.yaml)؛ وهنا ما كان مكتوباً بالأدوار في الدوال:
-- (1) الرتبة: الثلاثة في المرتبة العليا نفسها (5)، فيتصرف كل منهم في حسابات الآخرين كما كان المدير وحده؛
-- (2) رفع المحاضر وإدارة أنواع الطلبيات للثلاثة؛
-- (3) طلبية مشرف المركز تُعتمد اعتماداً واحداً من الإدارة: الخطوة «مشرف المركز» تُتخطى إن كان صاحب الطلب يملك صلاحيتها.

create or replace function private.user_rank(p_user uuid) returns int
language sql stable security definer
set search_path = ''
as $$
  select coalesce(max(r), 0) from (
    select case when ur.role in ('admin', 'general_supervisor', 'secretary') then 5 else 2 end as r
    from public.user_global_roles ur where ur.user_id = p_user
    union all
    select case m.role when 'center_supervisor' then 2 else 1 end
    from public.center_memberships m where m.user_id = p_user and m.active
  ) t
$$;

create or replace function private.can_manage_documents(p_category text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'secretary', 'general_supervisor'))
$$;

create or replace function private.can_manage_request_types() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'secretary', 'general_supervisor'))
$$;

alter table public.workflow_steps add column skip_if_requester_eligible boolean not null default false;
update public.workflow_steps set skip_if_requester_eligible = true
 where definition_id = '7f000000-0000-4000-8000-000000000001' and step_no = 1;

create or replace function private.start_workflow(p_entity_type text, p_entity_id uuid, p_center uuid, p_requester uuid,
                                       p_amount numeric default null, p_currency text default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  i public.workflow_instances;
  d public.workflow_definitions;
  v_snapshot jsonb;
begin
  select * into i from public.workflow_instances where entity_type = p_entity_type and entity_id = p_entity_id
     and status in ('in_progress', 'returned') for update;
  if found then
    if i.status = 'in_progress' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'workflow_in_progress')); end if;
    update public.workflow_instances set status = 'in_progress', current_step = 1, version = version + 1, updated_at = now()
     where id = i.id;
    return i.id;
  end if;

  select * into d from public.workflow_definitions w
   where w.entity_type = p_entity_type and w.active
     and exists (select 1 from public.workflow_steps s where s.definition_id = w.id)
     and (w.conditions ->> 'min_amount' is null or coalesce(p_amount, 0) >= (w.conditions ->> 'min_amount')::numeric)
     and (w.conditions ->> 'max_amount' is null or coalesce(p_amount, 0) <= (w.conditions ->> 'max_amount')::numeric)
     and (w.conditions ->> 'currency' is null or p_currency is null or w.conditions ->> 'currency' = p_currency)
     and (w.conditions -> 'center_ids' is null or w.conditions -> 'center_ids' ? p_center::text)
   order by w.priority desc, w.created_at
   limit 1;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_workflow_definition')); end if;

  select jsonb_build_object('id', d.id, 'name', d.name, 'version', d.version, 'steps',
           jsonb_agg(jsonb_build_object('step_no', s.step_no, 'name', s.name, 'approver_permissions', to_jsonb(s.approver_permissions),
                     'scope', s.scope, 'can_edit', s.can_edit, 'sla_hours', s.sla_hours,
                     'allow_same_actor_as_previous', s.allow_same_actor_as_previous,
                     'skip_if_requester_eligible', s.skip_if_requester_eligible) order by s.step_no))
    into v_snapshot
    from public.workflow_steps s where s.definition_id = d.id;
  -- D87: خطوة معلَّمة «تُتخطى إن كان صاحب الطلب يملك صلاحيتها» (مثل خطوة مشرف المركز لطلبية المشرف نفسه)،
  -- ما بقيت بعدها خطوة واحدة على الأقل (لا اعتماد تلقائي أبداً)؛ وتُعاد أرقام الخطوات
  select jsonb_set(v_snapshot, '{steps}', coalesce(jsonb_agg(x.s || jsonb_build_object('step_no', x.n) order by x.n), '[]'::jsonb))
    into v_snapshot
    from (select s, row_number() over (order by (s ->> 'step_no')::int) as n
            from jsonb_array_elements(v_snapshot -> 'steps') s
           where not (coalesce((s ->> 'skip_if_requester_eligible')::boolean, false)
                      and private.workflow_step_eligible(p_requester, 'aal2', s, p_center))) x;
  if jsonb_array_length(v_snapshot -> 'steps') = 0 then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_workflow_definition'));
  end if;
  insert into public.workflow_instances (entity_type, entity_id, center_id, requester_id, definition_id, definition_snapshot)
  values (p_entity_type, p_entity_id, p_center, p_requester, d.id, v_snapshot) returning * into i;
  return i.id;
end
$$;

create or replace function private.save_workflow_definition(p_id uuid, p_entity_type text, p_name text, p_conditions jsonb, p_priority int,
                                                 p_active boolean, p_steps jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.workflow_definitions;
  v_step jsonb;
  v_no smallint := 0;
begin
  if not private.has_permission('workflows.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'workflows.manage'));
  end if;
  if p_steps is null or jsonb_typeof(p_steps) <> 'array' or jsonb_array_length(p_steps) not between 1 and 10 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('steps')));
  end if;
  begin
    if p_id is null then
      insert into public.workflow_definitions (entity_type, name, conditions, priority, active)
      values (p_entity_type, btrim(p_name), coalesce(p_conditions, '{}'::jsonb), coalesce(p_priority, 0), coalesce(p_active, true))
      returning * into d;
    else
      update public.workflow_definitions set name = btrim(p_name), conditions = coalesce(p_conditions, '{}'::jsonb),
             priority = coalesce(p_priority, 0), active = coalesce(p_active, true), version = version + 1
       where id = p_id and entity_type = p_entity_type returning * into d;
      if not found then perform private.raise_error('not_found'); end if;
      delete from public.workflow_steps where definition_id = d.id;
    end if;
    for v_step in select * from jsonb_array_elements(p_steps) loop
      v_no := v_no + 1;
      if exists (select 1 from jsonb_array_elements_text(v_step -> 'approver_permissions') perm
                  where not exists (select 1 from public.permissions pm where pm.code = perm)) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('approver_permissions'), 'row', v_no));
      end if;
      insert into public.workflow_steps (definition_id, step_no, name, approver_permissions, scope, can_edit, sla_hours, allow_same_actor_as_previous,
                                         skip_if_requester_eligible)
      values (d.id, v_no, btrim(v_step ->> 'name'),
              array(select jsonb_array_elements_text(v_step -> 'approver_permissions')),
              coalesce(v_step ->> 'scope', 'academy'), coalesce((v_step ->> 'can_edit')::boolean, false),
              nullif(v_step ->> 'sla_hours', '')::int, coalesce((v_step ->> 'allow_same_actor_as_previous')::boolean, false),
              coalesce((v_step ->> 'skip_if_requester_eligible')::boolean, false));
    end loop;
  exception when check_violation or not_null_violation or invalid_text_representation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('steps'), 'row', v_no));
  end;
  return to_jsonb(d);
end
$$;
