-- إشارة خفيفة للمراسلات (D68): عدد غير المقروء وآخر رسالة في محادثات المستخدم، يستعلمها المتصفح دورياً
-- (استطلاع كل بضع ثوانٍ) ليحدّث الصفحة وحده عند وصول رسالة جديدة دون Realtime.
create function private.messages_signal() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'unread', private.unread_message_count(),
    'latest', (select max(m.created_at) from public.messages m
               join public.conversation_participants cp on cp.conversation_id = m.conversation_id and cp.user_id = (select auth.uid())))
$$;
revoke all on function private.messages_signal() from public, anon;
grant execute on function private.messages_signal() to authenticated;

create function public.messages_signal() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.messages_signal() $$;
revoke all on function public.messages_signal() from public, anon;
grant execute on function public.messages_signal() to authenticated;
