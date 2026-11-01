-- D88: نسخة PDF للطلبية تكتب «معتمد من: <الصفة> (<الاسم>)» بدل جدول مسار الاعتماد، فيحمل كل إجراء صفة صاحبه.
create function private.actor_title(p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (select case r.role when 'admin' then 'مدير الأكاديمية' when 'general_supervisor' then 'المشرف العام' when 'secretary' then 'السكرتير العام'
                        when 'hifz_supervisor' then 'مشرف التحفيظ' when 'courses_supervisor' then 'مشرف الدورات' when 'accountant' then 'المحاسب' else null end
       from public.user_global_roles r where r.user_id = p_user
      order by case r.role when 'admin' then 1 when 'general_supervisor' then 2 when 'secretary' then 3 else 4 end limit 1),
    (select 'مشرف المركز' from public.center_memberships m where m.user_id = p_user and m.active and m.role = 'center_supervisor' limit 1),
    'المعتمِد')
$$;
revoke all on function private.actor_title(uuid) from public, anon, authenticated;

create or replace function private.get_workflow(p_entity_type text, p_entity_id uuid) returns jsonb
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
                                 'comment', a.comment, 'at', a.at, 'actor_id', a.actor_id, 'actor_name', p.full_name,
                                 'actor_title', private.actor_title(a.actor_id)) order by a.at)
                           from public.workflow_actions a left join public.profiles p on p.id = a.actor_id where a.instance_id = i.id), '[]'::jsonb),
    'my_mode', private.workflow_actor_mode(i, v_actor, (select auth.jwt() ->> 'aal')));
end
$$;
