create or replace function private.get_conversation(p_conversation uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.conversations;
  result jsonb;
begin
  if not private.current_user_active() or not exists (select 1 from public.conversation_participants where conversation_id = p_conversation and user_id = v_actor) then
    perform private.raise_error('not_found');
  end if;
  select * into c from public.conversations where id = p_conversation;
  update public.conversation_participants set last_read_at = now() where conversation_id = p_conversation and user_id = v_actor;
  -- One snapshot covers the visible messages and the exact notification IDs to clear.
  -- Include alerts already read on another device, which may still be in the Android tray.
  with alerts as materialized (
    select n.id from public.notifications n
     where n.user_id = v_actor and n.kind = 'message' and n.entity_type = 'conversation'
       and n.entity_id = p_conversation
  ), marked as (
    update public.notifications n set read_at = now()
      from alerts a where n.id = a.id and n.user_id = v_actor and n.read_at is null
  )
  select jsonb_build_object(
    'notification_ids', (select coalesce(jsonb_agg(id), '[]'::jsonb) from alerts),
    'id', c.id, 'subject', c.subject,
    'participants', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name), '[]')
                     from public.conversation_participants x join public.profiles p on p.id = x.user_id where x.conversation_id = c.id),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'sender_id', m.sender_id, 'sender', p.full_name, 'body', m.body, 'created_at', m.created_at) order by m.created_at), '[]')
                 from public.messages m join public.profiles p on p.id = m.sender_id where m.conversation_id = c.id)) into result;
  return result;
end
$$;
