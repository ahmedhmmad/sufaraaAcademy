-- D89: (1) بنود الطلبية تظهر لكل معتمِد بقرار لكل بند (موافق، غير موافق، تغيير العدد)، فخطوة مشرف المركز تعدّل أيضاً؛
-- (2) المعتمِد يختار وجهة الإعادة: للخطوة السابقة (المعتمِد الأدنى يراجع التعديلات ويعتمد من جديد) أو لصاحب الطلب؛
-- (3) تعديلات البنود محفوظة في الحالتين (approved_*)، وصاحب الطلب يرى المعتمد ويبدأ تعديله منه.

alter table public.workflow_actions drop constraint workflow_actions_action_check;
alter table public.workflow_actions add constraint workflow_actions_action_check check (action in ('approve', 'reject', 'return', 'return_prev'));
alter table public.request_events drop constraint request_events_action_check;
alter table public.request_events add constraint request_events_action_check
  check (action in ('created', 'submitted', 'edited', 'step_approved', 'returned', 'returned_to_step', 'resubmitted', 'approved', 'rejected',
                    'execution_started', 'fulfilled', 'cancelled'));

update public.workflow_steps set can_edit = true
 where definition_id = '7f000000-0000-4000-8000-000000000001';

create or replace function private.act_on_approval(p_instance uuid, p_step_no int, p_expected_version int, p_action text, p_comment text) returns jsonb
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
  if p_action not in ('approve', 'reject', 'return', 'return_prev') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('action')));
  end if;
  if p_action in ('reject', 'return', 'return_prev') and char_length(btrim(coalesce(p_comment, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('comment')));
  end if;
  -- (1) القفل
  select * into i from public.workflow_instances where id = p_instance for update;
  if not found then perform private.raise_error('not_found'); end if;
  -- (2) الحالة، (3) الخطوة (لا تخطي، AC-5.3)، (4) النسخة (AC-5.2)
  if i.status <> 'in_progress' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'workflow_not_in_progress')); end if;
  if p_step_no is distinct from i.current_step then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'wrong_step')); end if;
  if p_expected_version is distinct from i.version then perform private.raise_error('stale_version'); end if;
  if p_action = 'return_prev' and i.current_step <= 1 then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_previous_step'));
  end if;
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
  elsif p_action = 'return_prev' then
    -- D89: إعادة للخطوة السابقة (لا لصاحب الطلب): دورة جديدة تبدأ من الخطوة السابقة، والتعديلات على الكيان باقية
    update public.workflow_instances set cycle = cycle + 1, current_step = current_step - 1, version = version + 1, updated_at = now()
     where id = i.id returning * into i;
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

create or replace function private.decide_request(p_id uuid, p_decision text, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  i public.workflow_instances;
  v_res jsonb;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_decision not in ('approved', 'rejected', 'returned', 'returned_prev') then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('decision'))); end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'in_review' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_in_inbox')); end if;
  select * into i from public.workflow_instances where entity_type = 'request' and entity_id = p_id and status = 'in_progress';
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_in_inbox')); end if;
  v_res := private.act_on_approval(i.id, i.current_step, i.version,
             case p_decision when 'approved' then 'approve' when 'rejected' then 'reject' when 'returned_prev' then 'return_prev' else 'return' end, p_note);
  insert into public.request_events (request_id, actor_id, action, note)
  values (p_id, (select auth.uid()), case when p_decision = 'approved' and v_res ->> 'status' = 'in_progress' then 'step_approved'
                                                   when p_decision = 'returned_prev' then 'returned_to_step' else p_decision end,
          nullif(btrim(p_note), ''));
  select * into r from public.requests where id = p_id;
  return to_jsonb(r) || jsonb_build_object('workflow', v_res);
end
$$;
