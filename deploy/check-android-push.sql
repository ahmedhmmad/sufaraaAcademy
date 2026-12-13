-- Manual verification on a populated database. Run as postgres with ON_ERROR_STOP.
-- All generated registrations, deliveries and read receipts are rolled back.
begin;
set local lock_timeout = '2s';
do $$
declare r record; d uuid; n uuid; t text; k int; total int:=0;
begin
for r in with roles as (select role::text role,user_id from user_global_roles union all select role::text,user_id from center_memberships where active union all select account_kind::text,id from profiles where account_kind in ('student','guardian')) select distinct on (role) role,user_id from roles join profiles p on p.id=user_id where active and not must_change_password order by role,user_id loop
perform set_config('request.jwt.claim.sub',r.user_id::text,true);
perform set_config('request.jwt.claims',json_build_object('sub',r.user_id,'role','authenticated','aal','aal2')::text,true);
t:='test-'||gen_random_uuid();
d:=(public.register_device('android','1.4.9',encode(uuid_send(gen_random_uuid())||uuid_send(gen_random_uuid()),'base64'),null)->>'device_id')::uuid;
perform public.device_heartbeat(d,'1.4.9',0,null,t);
k:=public.unread_notification_count();
insert into notifications(user_id,kind,title,body) values(r.user_id,'activity_submitted','test','test') returning id into n;
if not exists(select from public.admin_android_claim(gen_random_uuid()) c where c.notification_id=n and c.device_id=d and c.token=t) then raise exception 'delivery failure %',r.role;end if;
if public.unread_notification_count()<>k+1 then raise exception 'count %',r.role;end if;
if public.mark_notifications_read(array[n])<>1 then raise exception 'read %',r.role;end if;
if public.mark_notifications_read(array[n])<>0 or public.unread_notification_count()<>k then raise exception 'duplicate %',r.role;end if;
raise notice 'PASS %',r.role;total:=total+1;
end loop;
if total=0 then raise exception 'no test accounts'; end if;
raise notice 'total %',total;
end $$;
rollback;
