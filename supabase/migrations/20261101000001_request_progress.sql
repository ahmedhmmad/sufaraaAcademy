-- D86: تقدّم مسار الاعتماد لقائمة الطلبيات (الخطوة الحالية من كم، واسمها، والمصعَّدة)، لمن يرى الطلبية.
-- القائمة كانت تعرض «قيد الاعتماد» وحدها، فلا يعرف المشرف أن الطلبية اعتُمدت في خطوة وتنتظر التالية.
create function private.request_progress(p_ids uuid[]) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_object_agg(i.entity_id, jsonb_build_object(
           'current_step', i.current_step, 'steps', jsonb_array_length(i.definition_snapshot -> 'steps'),
           'step_name', private.workflow_current_step(i) ->> 'name', 'cycle', i.cycle,
           'escalated', private.workflow_step_escalated(private.workflow_current_step(i), i.center_id, i.requester_id))), '{}'::jsonb)
    from public.workflow_instances i
    join public.requests r on r.id = i.entity_id
   where i.entity_type = 'request' and i.status = 'in_progress' and i.entity_id = any (p_ids[1:200])
     and private.can_see_request(r.center_id, r.requester_id)
$$;
revoke all on function private.request_progress(uuid[]) from public, anon;
grant execute on function private.request_progress(uuid[]) to authenticated;
create function public.request_progress(p_ids uuid[]) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.request_progress(p_ids) $$;
revoke all on function public.request_progress(uuid[]) from public, anon;
grant execute on function public.request_progress(uuid[]) to authenticated;
