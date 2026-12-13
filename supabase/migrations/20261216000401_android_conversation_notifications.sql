-- Keep one independently readable notification per message and recipient.
create or replace function private.message_notify() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_subject text;
  v_sender text;
  v_user uuid;
begin
  select coalesce(nullif(btrim(c.subject), ''), 'محادثة') into v_subject
    from public.conversations c where c.id = new.conversation_id;
  select full_name into v_sender from public.profiles where id = new.sender_id;
  for v_user in select cp.user_id from public.conversation_participants cp
                 where cp.conversation_id = new.conversation_id and cp.user_id <> new.sender_id loop
    perform private.notify(v_user, 'message', 'رسالة جديدة من ' || coalesce(v_sender, ''), left(v_subject, 200),
                           '/correspondence', 'conversation', new.conversation_id);
  end loop;
  return null;
end $$;

-- Keep the existing lease and retry policy. Never send message text or a navigation URL to FCM.
create function public.admin_android_claim_v2(p_lease uuid)
returns table(notification_id uuid, device_id uuid, token text, message_title text)
language sql security definer set search_path = '' as $$
  select q.notification_id, q.device_id, q.token,
    case when n.kind = 'message' and n.entity_type = 'conversation'
      then left(coalesce(nullif(btrim(c.subject), ''), n.title), 200) end
    from public.admin_android_claim(p_lease) q
    join public.notifications n on n.id = q.notification_id
    left join public.conversations c on c.id = n.entity_id and n.entity_type = 'conversation'
$$;
revoke all on function public.admin_android_claim_v2(uuid) from public, anon, authenticated;
grant execute on function public.admin_android_claim_v2(uuid) to service_role;

-- Resolve the target from the signed-in user's own inbox, even beyond the first 50 rows.
create function public.open_mobile_notification(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  item public.notifications;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into item from public.notifications n where n.id = p_id and n.user_id = auth.uid();
  if not found then perform private.raise_error('not_found'); end if;
  perform private.mark_notifications_read(array[p_id]);
  return jsonb_build_object('kind',item.kind,'entity_type',item.entity_type,'entity_id',item.entity_id,'link',item.link);
end $$;
revoke all on function public.open_mobile_notification(uuid) from public, anon;
grant execute on function public.open_mobile_notification(uuid) to authenticated;
notify pgrst, 'reload schema';
