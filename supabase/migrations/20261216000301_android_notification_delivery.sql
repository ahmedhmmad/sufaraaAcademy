-- One delivery per registered Android installation. Never store a second copy of a token.
create table private.android_delivery (
  notification_id uuid references public.notifications(id) on delete cascade,
  device_id uuid references public.devices(id) on delete cascade,
  due_at timestamptz not null default now(),
  attempts int not null default 0,
  lease uuid,
  primary key (notification_id, device_id)
);
revoke all on private.android_delivery from public, anon, authenticated;
create index android_delivery_due on private.android_delivery(due_at);

create function private.enqueue_android_delivery() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into private.android_delivery(notification_id, device_id)
  select new.id, d.id from public.devices d
  where d.user_id = new.user_id and d.platform = 'android'
    and d.revoked_at is null and d.fcm_token is not null;
  return new;
end $$;
revoke all on function private.enqueue_android_delivery() from public, anon, authenticated;
create trigger notifications_android after insert on public.notifications
  for each row when (new.read_at is null) execute function private.enqueue_android_delivery();

create function public.admin_android_claim(p_lease uuid)
returns table(notification_id uuid, device_id uuid, token text)
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.android_delivery q
  where q.due_at <= now() and (q.attempts >= 6 or not exists (
    select 1 from public.notifications n join public.devices d on d.user_id = n.user_id
    join public.profiles p on p.id = n.user_id
    where n.id = q.notification_id and d.id = q.device_id and p.active and not p.must_change_password
      and n.read_at is null and n.created_at > now() - interval '1 day'
      and d.revoked_at is null and d.platform = 'android' and d.fcm_token is not null
  ));
  return query
    with picked as (
      select q.notification_id, q.device_id, d.fcm_token
      from private.android_delivery q join public.devices d on d.id = q.device_id
      join public.notifications n on n.id = q.notification_id and n.user_id = d.user_id
      where q.due_at <= now() and n.read_at is null and d.revoked_at is null and d.fcm_token is not null
      order by q.due_at limit 40 for update of q skip locked
    )
    update private.android_delivery q set attempts = attempts + 1, lease = p_lease,
      due_at = now() + interval '2 minutes'
    from picked b where q.notification_id = b.notification_id and q.device_id = b.device_id
    returning q.notification_id, q.device_id, b.fcm_token;
end $$;

create function public.admin_android_finish(p_lease uuid, p_notification uuid, p_device uuid,
                                             p_result text, p_token text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_result = 'retry' then
    update private.android_delivery set due_at = now() + interval '1 minute' * power(2, attempts - 1), lease = null
      where notification_id = p_notification and device_id = p_device and lease = p_lease;
  elsif p_result in ('sent', 'unregistered') then
    delete from private.android_delivery
      where notification_id = p_notification and device_id = p_device and lease = p_lease;
    if found and p_result = 'unregistered' then
      update public.devices set fcm_token = null where id = p_device and fcm_token = p_token;
    end if;
  end if;
end $$;
revoke all on function public.admin_android_claim(uuid), public.admin_android_finish(uuid,uuid,uuid,text,text)
  from public, anon, authenticated;
grant execute on function public.admin_android_claim(uuid), public.admin_android_finish(uuid,uuid,uuid,text,text)
  to service_role;
notify pgrst, 'reload schema';
