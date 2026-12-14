-- A snapshot updates last_seen_at but does not contain queue counters.
-- Preserve the device report verbatim, including needs_attention.
alter table public.devices add column queue_reported_at timestamptz;
create function private.stamp_queue_report() returns trigger
language plpgsql set search_path='' as $$
begin
  new.queue_reported_at := now();
  return new;
end $$;
revoke all on function private.stamp_queue_report() from public,anon,authenticated;
create trigger stamp_queue_report before update of pending_ops_reported on public.devices
for each row execute function private.stamp_queue_report();

create or replace function public.mobile_health() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if private.has_permission('settings.manage',null) is not true then raise exception 'forbidden'; end if;
 return (with reports as (
 select app_version,pending_ops_reported,fcm_token,
   coalesce(sync_anchor_at > queue_reported_at,
     -- Legacy devices lack an exact report time. Only classify when the last
     -- contact was a snapshot and a matching successful sync preceded it.
     sync_anchor_at=last_seen_at and oldest_pending_at < sync_anchor_at
     and exists (select 1 from private.sync_ops o where o.device_id=d.id
       and o.user_id=d.user_id and o.received_at between d.oldest_pending_at and d.sync_anchor_at
       and o.status='applied'),false) as superseded
 from public.devices d where revoked_at is null and platform='android'
 and last_seen_at>=now()-interval '7 days'
 ), devices as (
 select coalesce(app_version,'unknown') version,count(*) active,coalesce(sum(pending_ops_reported) filter(where not superseded),0) pending,
 coalesce(sum(pending_ops_reported) filter(where superseded),0) unconfirmed,
 count(*) filter(where fcm_token is not null) registered
 from reports group by 1),
 stats as (select version,jsonb_object_agg(metric,total) metrics from
 (select version,metric,sum(amount) total from private.mobile_daily where day>=current_date-6 group by 1,2) t group by version)
 select coalesce(jsonb_agg(to_jsonb(r)),'[]'::jsonb) from
 (select version,active,pending,unconfirmed,registered,metrics from devices full join stats using(version) order by active desc nulls last) r);
end $$;
