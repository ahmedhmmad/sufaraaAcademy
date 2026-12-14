-- Public release text only. Health data stays behind the settings permission.
create table private.mobile_policy (
 singleton boolean primary key default true check(singleton),
 latest text not null, minimum text not null, notes text not null,
 maintenance boolean not null, notice text not null,
 changed_by uuid not null, changed_at timestamptz not null default now()
);
create table private.mobile_daily (
 day date not null default current_date,
 device uuid not null references public.devices(id) on delete cascade,
 version text not null,
 metric text not null,
 amount bigint not null,
 primary key(day,device,version,metric)
);
revoke all on private.mobile_daily,private.mobile_policy from public,anon,authenticated;

create function public.mobile_policy() returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('latest_app_version',latest,'min_app_version',minimum,
 'release_notes',notes,'maintenance',maintenance,'maintenance_message',notice) from private.mobile_policy;
$$;
grant execute on function public.mobile_policy() to anon,authenticated;

create function public.set_mobile_policy(p_latest text,p_minimum text,p_notes text,p_maintenance boolean,p_notice text,p_available boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if private.has_permission('settings.manage',null) is not true then raise exception 'forbidden'; end if;
 if p_latest !~ '^[0-9]{1,4}[.][0-9]{1,4}[.][0-9]{1,4}$' or p_minimum !~ '^[0-9]{1,4}[.][0-9]{1,4}[.][0-9]{1,4}$'
 or string_to_array(p_minimum,'.')::int[]>string_to_array(p_latest,'.')::int[]
 or length(p_notes)>500 or length(p_notice)>300
 or (p_latest<>'0.0.0' and p_available is not true) then raise exception 'invalid_policy'; end if;
 insert into private.mobile_policy(latest,minimum,notes,maintenance,notice,changed_by)
 values(p_latest,p_minimum,p_notes,p_maintenance,p_notice,auth.uid())
 on conflict(singleton) do update set latest=excluded.latest,minimum=excluded.minimum,notes=excluded.notes,
 maintenance=excluded.maintenance,notice=excluded.notice,changed_by=auth.uid(),changed_at=now();
end $$;

create function public.record_mobile_health(p_device uuid,p_metrics jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare v text;
begin
 select coalesce(app_version,'unknown') into v from public.devices where id=p_device and user_id=auth.uid() and revoked_at is null;
 if not found then raise exception 'forbidden'; end if;
 if jsonb_typeof(p_metrics)<>'object' or pg_column_size(p_metrics)>2048 then raise exception 'invalid_metrics'; end if;
 insert into private.mobile_daily(device,version,metric,amount)
 select p_device,v,key,value::int from jsonb_each_text(p_metrics)
 where key in ('boot_ms','boot_n','save_ms','save_n','circle_ms','circle_n','framework','uncaught','network','sync_error','rejected','conflict','invalid','push_ok','push_error')
 and value ~ '^[0-9]{1,9}$'
 on conflict(day,device,version,metric) do update set amount=private.mobile_daily.amount+excluded.amount;
 delete from private.mobile_daily where day<current_date-30;
end $$;

create function public.mobile_health() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if private.has_permission('settings.manage',null) is not true then raise exception 'forbidden'; end if;
 return (with devices as (
 select coalesce(app_version,'unknown') version,count(*) active,sum(pending_ops_reported) pending,
 count(*) filter(where fcm_token is not null) registered
 from public.devices where revoked_at is null and platform='android' and last_seen_at>=now()-interval '7 days' group by 1),
 stats as (select version,jsonb_object_agg(metric,total) metrics from
 (select version,metric,sum(amount) total from private.mobile_daily where day>=current_date-6 group by 1,2) t group by version)
 select coalesce(jsonb_agg(to_jsonb(r)),'[]'::jsonb) from
 (select version,active,pending,registered,metrics from devices full join stats using(version) order by active desc nulls last) r);
end $$;
revoke all on function public.mobile_health(), public.record_mobile_health(uuid,jsonb), public.set_mobile_policy(text,text,text,boolean,text,boolean) from public,anon;
grant execute on function public.mobile_health(), public.record_mobile_health(uuid,jsonb), public.set_mobile_policy(text,text,text,boolean,text,boolean) to authenticated;

-- Re-evaluate the caller's complete authorized set on every request. Send only
-- changed circles; never let a cached id add a circle to the server's list.
create function public.mobile_snapshot(p_device uuid,p_known jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare snap jsonb; rows_ jsonb;
begin
 snap:=public.teacher_offline_snapshot(p_device);
 if jsonb_typeof(snap->'circles') is distinct from 'array' then raise exception 'bad_snapshot'; end if;
 select coalesce(jsonb_agg(case when p_known->>(item->>'id')=stamp
   then jsonb_build_object('id',item->>'id','_same',true,'_stamp',stamp)
   else item||jsonb_build_object('_stamp',stamp) end order by n),'[]'::jsonb) into rows_
 from (select item,n,encode(sha256(convert_to(item::text,'UTF8')),'hex') stamp
   from jsonb_array_elements(snap->'circles') with ordinality as t(item,n)) circles;
 return jsonb_set(snap,'{circles}',rows_);
end $$;
revoke all on function public.mobile_snapshot(uuid,jsonb) from public,anon;
grant execute on function public.mobile_snapshot(uuid,jsonb) to authenticated;

-- Count only a worker holding the current lease. No token or notification
-- content is copied. FCM acceptance is not device delivery.
create or replace function public.admin_android_finish(p_lease uuid, p_notification uuid, p_device uuid,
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
  else
    return;
  end if;
  if found then
    begin
      insert into private.mobile_daily(device,version,metric,amount)
      select id,coalesce(app_version,'unknown'),'fcm_'||p_result,1 from public.devices where id=p_device
      on conflict(day,device,version,metric) do update set amount=private.mobile_daily.amount+1;
    exception when others then
      raise warning 'android delivery statistics unavailable';
    end;
  end if;
end $$;
revoke all on function public.admin_android_finish(uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.admin_android_finish(uuid,uuid,uuid,text,text) to service_role;
notify pgrst, 'reload schema';
