-- المرحلة 7أ (spec/20، D81، D83): محرك الاعتماد العام (spec/02 §6، BR-4.1–4.3، AC-5.1–5.7).
-- عام لكل أنواع الكيانات: الكيان يبدأ مساراً بـ private.start_workflow، والمعتمِدون يتصرفون بـ act_on_approval،
-- والأثر النهائي على الكيان في المعاملة نفسها عبر private.workflow_outcome (يُعرَّف لكل نوع كيان عند ربطه).
-- قرارات D83: الخطوة تقبل عدة صلاحيات (approver_permissions)؛ الشخص نفسه لا يعتمد خطوتين في الدورة نفسها
-- إلا بإعداد للخطوة (D27)؛ التصعيد يظهر في صندوق المشرف العام (approvals.escalated) والإشعار مع 6-ب.

-- ---------------------------------------------------------------- الجداول
create table public.workflow_definitions (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null check (entity_type in ('request', 'expense', 'payroll_run', 'student_reward', 'certificate', 'data_request')),
  name text not null check (char_length(btrim(name)) between 2 and 200),
  -- {"min_amount":0,"max_amount":5000,"currency":"EGP","center_ids":[...]}؛ المفتاح الغائب لا يقيّد
  conditions jsonb not null default '{}'::jsonb check (jsonb_typeof(conditions) = 'object'),
  priority int not null default 0,
  active boolean not null default true,
  version int not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
create index workflow_definitions_pick_idx on public.workflow_definitions (entity_type, active, priority desc);
create trigger trg_stamp before insert or update on public.workflow_definitions for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.workflow_definitions for each row execute function private.audit_row();

create table public.workflow_steps (
  id uuid primary key default gen_random_uuid(),
  definition_id uuid not null references public.workflow_definitions (id) on delete cascade,
  step_no smallint not null check (step_no between 1 and 10),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  approver_permissions text[] not null check (cardinality(approver_permissions) between 1 and 5),
  scope text not null check (scope in ('entity_center', 'academy')),
  can_edit boolean not null default false,
  sla_hours int check (sla_hours is null or sla_hours > 0),
  allow_same_actor_as_previous boolean not null default false,
  unique (definition_id, step_no)
);
create trigger trg_audit after insert or update or delete on public.workflow_steps for each row execute function private.audit_row();

create table public.workflow_instances (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null,
  entity_id uuid not null,
  center_id uuid references public.centers (id),
  requester_id uuid not null,
  definition_id uuid references public.workflow_definitions (id),
  -- لقطة التعريف وخطواته وقت البدء: تعديل التعريف لا يمس الطلبات الجارية (AC-5.4)
  definition_snapshot jsonb not null,
  current_step smallint not null default 1,
  cycle int not null default 1,
  status text not null default 'in_progress' check (status in ('in_progress', 'approved', 'rejected', 'returned', 'cancelled')),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index workflow_instances_open_uq on public.workflow_instances (entity_type, entity_id) where status in ('in_progress', 'returned');
create index workflow_instances_status_idx on public.workflow_instances (status, entity_type);
create trigger trg_audit after insert or update or delete on public.workflow_instances for each row execute function private.audit_row();

create table public.workflow_actions (
  id uuid primary key default gen_random_uuid(),
  instance_id uuid not null references public.workflow_instances (id),
  step_no smallint not null,
  cycle int not null,
  actor_id uuid not null,
  action text not null check (action in ('approve', 'reject', 'return')),
  escalated boolean not null default false,
  comment text check (char_length(comment) <= 2000),
  at timestamptz not null default now(),
  unique (instance_id, step_no, cycle)
);

-- سجل الإجراءات للإضافة فقط
create function private.workflow_actions_append_only() returns trigger
language plpgsql set search_path = ''
as $$
begin
  perform private.raise_error('invalid_state', jsonb_build_object('reason', 'append_only'));
  return null;
end
$$;
revoke all on function private.workflow_actions_append_only() from public, anon, authenticated;
create trigger trg_append_only before update or delete on public.workflow_actions for each row execute function private.workflow_actions_append_only();

alter table public.workflow_definitions enable row level security;
alter table public.workflow_definitions force row level security;
alter table public.workflow_steps enable row level security;
alter table public.workflow_steps force row level security;
alter table public.workflow_instances enable row level security;
alter table public.workflow_instances force row level security;
alter table public.workflow_actions enable row level security;
alter table public.workflow_actions force row level security;
-- لا وصول مباشر: القراءة والكتابة عبر الدوال أدناه
revoke all on public.workflow_definitions, public.workflow_steps, public.workflow_instances, public.workflow_actions from anon, authenticated;

-- ---------------------------------------------------------------- خطافات الكيانات (تُعاد تعريفها عند ربط كل نوع)
-- الأثر النهائي على الكيان (approved / rejected / returned)، في معاملة الاعتماد نفسها
create function private.workflow_outcome(p_entity_type text, p_entity_id uuid, p_outcome text, p_actor uuid, p_comment text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  null;
end
$$;
-- هل يرى الفاعل الكيان (لعرض مسار اعتماده)
create function private.workflow_entity_visible(p_entity_type text, p_entity_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select false $$;
-- عنوان مختصر للكيان في صندوق «بانتظار اعتمادي»
create function private.workflow_entity_label(p_entity_type text, p_entity_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$ select '{}'::jsonb $$;
revoke all on function private.workflow_outcome(text, uuid, text, uuid, text), private.workflow_entity_visible(text, uuid),
  private.workflow_entity_label(text, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- الأهلية والتصعيد
-- هل يملك الفاعل إحدى صلاحيات الخطوة في نطاقها
create function private.workflow_step_eligible(p_actor uuid, p_aal text, p_step jsonb, p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from jsonb_array_elements_text(p_step -> 'approver_permissions') perm
     where private.has_permission_for(p_actor, perm, case when p_step ->> 'scope' = 'entity_center' then p_center end, p_aal))
$$;

-- الخطوة مُصعَّدة إذا لم يوجد مستخدم نشط مؤهل غير صاحب الطلب (BR-4.3)
create function private.workflow_step_escalated(p_step jsonb, p_center uuid, p_requester uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select not exists (
    select 1 from public.profiles p
     where p.active and not p.must_change_password and p.account_kind = 'staff' and p.id <> p_requester
       and private.workflow_step_eligible(p.id, 'aal2', p_step, p_center))
$$;

create function private.workflow_current_step(i public.workflow_instances) returns jsonb
language sql immutable set search_path = ''
as $$
  select s from jsonb_array_elements(i.definition_snapshot -> 'steps') s where (s ->> 'step_no')::int = i.current_step
$$;

-- هل يتصرف الفاعل في الخطوة الحالية، وهل بصفة التصعيد. يرجع null إن لم يحق له
create function private.workflow_actor_mode(i public.workflow_instances, p_actor uuid, p_aal text) returns text
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_step jsonb := private.workflow_current_step(i);
begin
  if v_step is null or i.status <> 'in_progress' or p_actor = i.requester_id then return null; end if;
  if not coalesce((v_step ->> 'allow_same_actor_as_previous')::boolean, false) and exists (
       select 1 from public.workflow_actions a where a.instance_id = i.id and a.cycle = i.cycle and a.actor_id = p_actor and a.action = 'approve') then
    return null;
  end if;
  if private.workflow_step_eligible(p_actor, p_aal, v_step, i.center_id) then return 'normal'; end if;
  if private.workflow_step_escalated(v_step, i.center_id, i.requester_id)
     and private.has_permission_for(p_actor, 'approvals.escalated', null, p_aal) then
    return 'escalated';
  end if;
  return null;
end
$$;
revoke all on function private.workflow_step_eligible(uuid, text, jsonb, uuid), private.workflow_step_escalated(jsonb, uuid, uuid),
  private.workflow_current_step(public.workflow_instances), private.workflow_actor_mode(public.workflow_instances, uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- البدء (يستدعيه الكيان عند الإرسال)
-- BR-4.1: أعلى أولوية بين التعريفات النشطة المنطبقة؛ لا تعريف → invalid_state، **ولا اعتماد تلقائي** (AC-5.7).
-- إن كان للكيان مسار مُعاد للتعديل: يُستأنف من الخطوة 1 بلقطته نفسها (الدورة زيدت عند الإعادة، AC-5.5).
create function private.start_workflow(p_entity_type text, p_entity_id uuid, p_center uuid, p_requester uuid,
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
                     'allow_same_actor_as_previous', s.allow_same_actor_as_previous) order by s.step_no))
    into v_snapshot
    from public.workflow_steps s where s.definition_id = d.id;
  insert into public.workflow_instances (entity_type, entity_id, center_id, requester_id, definition_id, definition_snapshot)
  values (p_entity_type, p_entity_id, p_center, p_requester, d.id, v_snapshot) returning * into i;
  return i.id;
end
$$;
revoke all on function private.start_workflow(text, uuid, uuid, uuid, numeric, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- الإجراء (BR-4.2)
create function private.act_on_approval(p_instance uuid, p_step_no int, p_expected_version int, p_action text, p_comment text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  i public.workflow_instances;
  v_actor uuid := (select auth.uid());
  v_aal text := (select auth.jwt() ->> 'aal');
  v_mode text;
  v_steps int;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_action not in ('approve', 'reject', 'return') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('action')));
  end if;
  if p_action in ('reject', 'return') and char_length(btrim(coalesce(p_comment, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('comment')));
  end if;
  -- (1) القفل
  select * into i from public.workflow_instances where id = p_instance for update;
  if not found then perform private.raise_error('not_found'); end if;
  -- (2) الحالة، (3) الخطوة (لا تخطي، AC-5.3)، (4) النسخة (AC-5.2)
  if i.status <> 'in_progress' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'workflow_not_in_progress')); end if;
  if p_step_no is distinct from i.current_step then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'wrong_step')); end if;
  if p_expected_version is distinct from i.version then perform private.raise_error('stale_version'); end if;
  -- (6) SoD-1: صاحب الطلب لا يعتمد طلبه
  if v_actor = i.requester_id then perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_requester')); end if;
  -- (7) SoD-2: لا يعتمد الشخص نفسه خطوتين في الدورة نفسها إلا بإعداد الخطوة (D27/D83)
  if not coalesce((private.workflow_current_step(i) ->> 'allow_same_actor_as_previous')::boolean, false) and exists (
       select 1 from public.workflow_actions a where a.instance_id = i.id and a.cycle = i.cycle and a.actor_id = v_actor and a.action = 'approve') then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_same_actor'));
  end if;
  -- (5) الصلاحية في النطاق، أو التصعيد
  v_mode := private.workflow_actor_mode(i, v_actor, v_aal);
  if v_mode is null then perform private.raise_error('forbidden', jsonb_build_object('permission', 'approvals')); end if;
  -- (8) الإدراج (فريد لكل خطوة ودورة)
  insert into public.workflow_actions (instance_id, step_no, cycle, actor_id, action, escalated, comment)
  values (i.id, i.current_step, i.cycle, v_actor, p_action, v_mode = 'escalated', nullif(btrim(p_comment), ''));
  -- (9) الانتقال
  v_steps := jsonb_array_length(i.definition_snapshot -> 'steps');
  if p_action = 'approve' and i.current_step < v_steps then
    update public.workflow_instances set current_step = current_step + 1, version = version + 1, updated_at = now() where id = i.id returning * into i;
  elsif p_action = 'approve' then
    update public.workflow_instances set status = 'approved', version = version + 1, updated_at = now() where id = i.id returning * into i;
    perform private.workflow_outcome(i.entity_type, i.entity_id, 'approved', v_actor, p_comment);
  elsif p_action = 'reject' then
    update public.workflow_instances set status = 'rejected', version = version + 1, updated_at = now() where id = i.id returning * into i;
    perform private.workflow_outcome(i.entity_type, i.entity_id, 'rejected', v_actor, p_comment);
  else
    update public.workflow_instances set status = 'returned', cycle = cycle + 1, current_step = 1, version = version + 1, updated_at = now()
     where id = i.id returning * into i;
    perform private.workflow_outcome(i.entity_type, i.entity_id, 'returned', v_actor, p_comment);
  end if;
  -- (10) الإشعارات: مع 6-ب (D83)
  return jsonb_build_object('id', i.id, 'status', i.status, 'current_step', i.current_step, 'cycle', i.cycle, 'version', i.version,
                            'escalated', v_mode = 'escalated');
end
$$;
revoke all on function private.act_on_approval(uuid, int, int, text, text) from public, anon;
grant execute on function private.act_on_approval(uuid, int, int, text, text) to authenticated;

-- ---------------------------------------------------------------- القراءة
-- مسار اعتماد كيان: الخطوات ومن اعتمد ومتى، وهل يتصرف القارئ الآن
create function private.get_workflow(p_entity_type text, p_entity_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  i public.workflow_instances;
  v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into i from public.workflow_instances where entity_type = p_entity_type and entity_id = p_entity_id
   order by created_at desc limit 1;
  if not found then return null; end if;
  if not (i.requester_id = v_actor or private.workflow_entity_visible(p_entity_type, p_entity_id)) then
    perform private.raise_error('forbidden');
  end if;
  return jsonb_build_object(
    'id', i.id, 'status', i.status, 'current_step', i.current_step, 'cycle', i.cycle, 'version', i.version,
    'definition', i.definition_snapshot - 'steps',
    'steps', (select jsonb_agg(s - 'approver_permissions' || jsonb_build_object(
                'escalated', i.status = 'in_progress' and (s ->> 'step_no')::int = i.current_step
                             and private.workflow_step_escalated(s, i.center_id, i.requester_id)) order by (s ->> 'step_no')::int)
                from jsonb_array_elements(i.definition_snapshot -> 'steps') s),
    'actions', coalesce((select jsonb_agg(jsonb_build_object('step_no', a.step_no, 'cycle', a.cycle, 'action', a.action, 'escalated', a.escalated,
                                 'comment', a.comment, 'at', a.at, 'actor_id', a.actor_id, 'actor_name', p.full_name) order by a.at)
                           from public.workflow_actions a left join public.profiles p on p.id = a.actor_id where a.instance_id = i.id), '[]'::jsonb),
    'my_mode', private.workflow_actor_mode(i, v_actor, (select auth.jwt() ->> 'aal')));
end
$$;

-- صندوق «بانتظار اعتمادي»: كل مسار جارٍ يحق للقارئ التصرف في خطوته الحالية، والمصعَّد معلَّم
create function private.my_pending_approvals(p_entity_type text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_aal text := (select auth.jwt() ->> 'aal');
begin
  if not private.current_user_active() then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('instance_id', i.id, 'entity_type', i.entity_type, 'entity_id', i.entity_id, 'center_id', i.center_id,
                     'current_step', i.current_step, 'step_name', private.workflow_current_step(i) ->> 'name',
                     'steps', jsonb_array_length(i.definition_snapshot -> 'steps'), 'version', i.version,
                     'escalated', m.mode = 'escalated', 'since', i.updated_at,
                     'entity', private.workflow_entity_label(i.entity_type, i.entity_id)) order by i.updated_at)
      from public.workflow_instances i
     cross join lateral (select private.workflow_actor_mode(i, v_actor, v_aal) as mode) m
     where i.status = 'in_progress' and (p_entity_type is null or i.entity_type = p_entity_type) and m.mode is not null), '[]'::jsonb);
end
$$;
revoke all on function private.get_workflow(text, uuid), private.my_pending_approvals(text) from public, anon;
grant execute on function private.get_workflow(text, uuid), private.my_pending_approvals(text) to authenticated;

-- ---------------------------------------------------------------- تعريفات المسارات (workflows.manage، للمدير)
create function private.list_workflow_definitions(p_entity_type text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission('workflows.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'workflows.manage'));
  end if;
  return coalesce((select jsonb_agg(to_jsonb(d) || jsonb_build_object('steps',
            (select jsonb_agg(to_jsonb(s) - 'definition_id' order by s.step_no) from public.workflow_steps s where s.definition_id = d.id))
            order by d.priority desc, d.created_at)
    from public.workflow_definitions d where p_entity_type is null or d.entity_type = p_entity_type), '[]'::jsonb);
end
$$;

-- إنشاء أو تعديل تعريف بخطواته كاملة. التعديل يزيد النسخة، والجارية تكمل بلقطتها (AC-5.4)
create function private.save_workflow_definition(p_id uuid, p_entity_type text, p_name text, p_conditions jsonb, p_priority int,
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
      insert into public.workflow_steps (definition_id, step_no, name, approver_permissions, scope, can_edit, sla_hours, allow_same_actor_as_previous)
      values (d.id, v_no, btrim(v_step ->> 'name'),
              array(select jsonb_array_elements_text(v_step -> 'approver_permissions')),
              coalesce(v_step ->> 'scope', 'academy'), coalesce((v_step ->> 'can_edit')::boolean, false),
              nullif(v_step ->> 'sla_hours', '')::int, coalesce((v_step ->> 'allow_same_actor_as_previous')::boolean, false));
    end loop;
  exception when check_violation or not_null_violation or invalid_text_representation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('steps'), 'row', v_no));
  end;
  return to_jsonb(d);
end
$$;
revoke all on function private.list_workflow_definitions(text), private.save_workflow_definition(uuid, text, text, jsonb, int, boolean, jsonb) from public, anon;
grant execute on function private.list_workflow_definitions(text), private.save_workflow_definition(uuid, text, text, jsonb, int, boolean, jsonb) to authenticated;

-- ---------------------------------------------------------------- الواجهات العامة (invoker)
create function public.act_on_approval(p_instance uuid, p_step_no int, p_expected_version int, p_action text, p_comment text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.act_on_approval(p_instance, p_step_no, p_expected_version, p_action, p_comment) $$;
create function public.get_workflow(p_entity_type text, p_entity_id uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_workflow(p_entity_type, p_entity_id) $$;
create function public.my_pending_approvals(p_entity_type text default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_pending_approvals(p_entity_type) $$;
create function public.list_workflow_definitions(p_entity_type text default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_workflow_definitions(p_entity_type) $$;
create function public.save_workflow_definition(p_id uuid, p_entity_type text, p_name text, p_conditions jsonb, p_priority int,
                                                p_active boolean, p_steps jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.save_workflow_definition(p_id, p_entity_type, p_name, p_conditions, p_priority, p_active, p_steps) $$;
revoke all on function public.act_on_approval(uuid, int, int, text, text), public.get_workflow(text, uuid), public.my_pending_approvals(text),
  public.list_workflow_definitions(text), public.save_workflow_definition(uuid, text, text, jsonb, int, boolean, jsonb) from public, anon;
grant execute on function public.act_on_approval(uuid, int, int, text, text), public.get_workflow(text, uuid), public.my_pending_approvals(text),
  public.list_workflow_definitions(text), public.save_workflow_definition(uuid, text, text, jsonb, int, boolean, jsonb) to authenticated;
