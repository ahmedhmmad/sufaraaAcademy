-- D85: الإشعارات داخل التطبيق (جزء من 6-ب قُدِّم بطلب المالك). عامة لكل أجزاء النظام؛ أول مستعمل لها مسار الاعتماد:
-- عند وصول خطوة إلى معتمِديها (ومنهم المصعَّد إليهم) يُخطَرون، وعند القرار النهائي أو الإعادة يُخطَر صاحب الطلب.
-- البريد وإشعارات الجوال (FCM) وتذكيرات SLA تبقى مؤجلة (6-ب).

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (char_length(kind) between 2 and 60),
  title text not null check (char_length(title) between 1 and 200),
  body text check (char_length(body) <= 1000),
  link text check (link ~ '^/[A-Za-z0-9/_?=&.-]*$'),
  entity_type text,
  entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);
create index notifications_unread_idx on public.notifications (user_id) where read_at is null;
alter table public.notifications enable row level security;
alter table public.notifications force row level security;
create policy notifications_select on public.notifications for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.notifications from anon, authenticated;
grant select on public.notifications to authenticated;

-- الإضافة من دوال النظام وحدها
create function private.notify(p_user uuid, p_kind text, p_title text, p_body text, p_link text, p_entity_type text, p_entity_id uuid) returns void
language sql security definer set search_path = ''
as $$
  insert into public.notifications (user_id, kind, title, body, link, entity_type, entity_id)
  select p_user, p_kind, p_title, p_body, p_link, p_entity_type, p_entity_id
   where exists (select 1 from public.profiles p where p.id = p_user and p.active)
$$;
revoke all on function private.notify(uuid, text, text, text, text, text, uuid) from public, anon, authenticated;

create function private.my_notifications(p_limit int) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(to_jsonb(n) - 'user_id' order by n.created_at desc), '[]'::jsonb)
    from (select * from public.notifications where user_id = (select auth.uid()) and private.current_user_active()
           order by created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) n
$$;

create function private.mark_notifications_read(p_ids uuid[]) returns int
language plpgsql security definer set search_path = ''
as $$
declare n int;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  update public.notifications set read_at = now()
   where user_id = (select auth.uid()) and read_at is null and (p_ids is null or id = any (p_ids));
  get diagnostics n = row_count;
  return n;
end
$$;

create function private.unread_notification_count() returns int
language sql stable security definer set search_path = ''
as $$
  select case when private.current_user_active() then
    (select count(*)::int from public.notifications where user_id = (select auth.uid()) and read_at is null) else 0 end
$$;

-- إشارة التحديث الحي (D68) تحمل الإشعارات أيضاً
create or replace function private.messages_signal() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'unread', private.unread_message_count(),
    'latest', case when private.current_user_active() then (
      select max(m.created_at) from public.messages m
      join public.conversation_participants cp on cp.conversation_id = m.conversation_id and cp.user_id = (select auth.uid())) end,
    'notifications', private.unread_notification_count(),
    'notif_latest', case when private.current_user_active() then (
      select max(created_at) from public.notifications where user_id = (select auth.uid())) end)
$$;

revoke all on function private.my_notifications(int), private.mark_notifications_read(uuid[]), private.unread_notification_count() from public, anon;
grant execute on function private.my_notifications(int), private.mark_notifications_read(uuid[]), private.unread_notification_count() to authenticated;
create function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_notifications(p_limit) $$;
create function public.mark_notifications_read(p_ids uuid[] default null) returns int
language sql volatile security invoker set search_path = '' as $$ select private.mark_notifications_read(p_ids) $$;
create function public.unread_notification_count() returns int
language sql stable security invoker set search_path = '' as $$ select private.unread_notification_count() $$;
revoke all on function public.my_notifications(int), public.mark_notifications_read(uuid[]), public.unread_notification_count() from public, anon;
grant execute on function public.my_notifications(int), public.mark_notifications_read(uuid[]), public.unread_notification_count() to authenticated;

-- ---------------------------------------------------------------- D85: المصعَّد يعتمده المشرف العام أو المدير
-- (صلاحية approvals.escalated للمدير في 20261031000020؛ والمحرك يفحصها كما هي، فلا تغيير في الدوال)

-- ---------------------------------------------------------------- الطلبيات تنتقل إلى /requests (D85)
create or replace function private.workflow_entity_label(p_entity_type text, p_entity_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'request' then (select jsonb_build_object('number', r.number, 'title', r.title, 'center', c.name, 'priority', r.priority,
                                                  'estimated_total', r.estimated_total, 'requester', p.full_name,
                                                  'kind', 'طلبية', 'link', '/requests/' || r.id)
                           from public.requests r join public.centers c on c.id = r.center_id left join public.profiles p on p.id = r.requester_id
                          where r.id = p_entity_id)
    else '{}'::jsonb end
$$;

-- ---------------------------------------------------------------- إشعارات مسار الاعتماد
create function private.workflow_notify() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_label jsonb := private.workflow_entity_label(new.entity_type, new.entity_id);
  v_what text := coalesce(v_label ->> 'kind', 'طلب') || ' ' || coalesce(v_label ->> 'number', '') || ': ' || coalesce(v_label ->> 'title', '');
  v_step jsonb;
  v_user uuid;
  v_mode text;
begin
  if new.status = 'in_progress' and (tg_op = 'INSERT' or old.status is distinct from new.status
                                     or old.current_step is distinct from new.current_step or old.cycle is distinct from new.cycle) then
    v_step := private.workflow_current_step(new);
    for v_user in select p.id from public.profiles p where p.active and not p.must_change_password and p.account_kind = 'staff' and p.id <> new.requester_id loop
      v_mode := private.workflow_actor_mode(new, v_user, 'aal2');
      if v_mode is not null then
        perform private.notify(v_user, 'approval_pending',
          case when v_mode = 'escalated' then 'مُصعَّد إليك للاعتماد' else 'بانتظار اعتمادك' end,
          v_what || ' · الخطوة: ' || coalesce(v_step ->> 'name', '') || coalesce(' · ' || (v_label ->> 'center'), ''),
          v_label ->> 'link', new.entity_type, new.entity_id);
      end if;
    end loop;
  elsif tg_op = 'UPDATE' and old.status = 'in_progress' and new.status in ('approved', 'rejected', 'returned') then
    perform private.notify(new.requester_id, 'approval_' || new.status,
      case new.status when 'approved' then 'اعتُمد طلبك' when 'rejected' then 'رُفض طلبك' else 'أُعيد طلبك للتعديل' end,
      v_what, v_label ->> 'link', new.entity_type, new.entity_id);
  end if;
  return null;
end
$$;
revoke all on function private.workflow_notify() from public, anon, authenticated;
create trigger trg_workflow_notify after insert or update on public.workflow_instances for each row execute function private.workflow_notify();
