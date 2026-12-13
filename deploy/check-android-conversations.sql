-- Manual rollback-only integration test on a populated database. Run as postgres with ON_ERROR_STOP.
begin;
do $$
declare c uuid; sender uuid; ids uuid[]; r record; d uuid; n uuid; t text; k int; total int:=0;
begin
for r in with roles as (select role::text role,user_id from user_global_roles union all select role::text,user_id from center_memberships where active union all select account_kind::text,id from profiles where account_kind in ('student','guardian')) select distinct on (role) role,user_id from roles join profiles p on p.id=user_id where active and not must_change_password order by role,user_id loop
perform set_config('request.jwt.claim.sub',r.user_id::text,true);
perform set_config('request.jwt.claims',json_build_object('sub',r.user_id,'role','authenticated','aal','aal2')::text,true);
t:='test-'||gen_random_uuid();
d:=(public.register_device('android','1.4.9',encode(uuid_send(gen_random_uuid())||uuid_send(gen_random_uuid()),'base64'),null)->>'device_id')::uuid;
perform public.device_heartbeat(d,'1.4.9',0,null,t);
k:=public.unread_notification_count();
select id into sender from profiles where active and id<>r.user_id limit 1;
insert into conversations(subject,created_by) values ('Test subject',sender) returning id into c;
insert into conversation_participants(conversation_id,user_id) values (c,sender),(c,r.user_id);
insert into messages(conversation_id,sender_id,body) values (c,sender,'First');
insert into messages(conversation_id,sender_id,body) values (c,sender,'Second');
if public.unread_notification_count()<>k+2 then raise exception 'count %',r.role; end if;
select array_agg(distinct q.notification_id) into ids from public.admin_android_claim_v2(gen_random_uuid()) q
where q.device_id=d and q.token=t and q.message_title='Test subject';
if cardinality(ids) is distinct from 2 then raise exception 'two alerts %',r.role; end if;
if exists(select 1 from notifications where entity_id=c and user_id=sender) then raise exception 'self'; end if;
foreach n in array ids loop
  if (public.open_mobile_notification(n)->>'entity_id')::uuid is distinct from c then raise exception 'route'; end if;
  perform public.open_mobile_notification(n);
  if public.unread_notification_count()<>k+(case when n=ids[1] then 1 else 0 end) then raise exception 'read %',r.role; end if;
end loop;
raise notice 'PASS %',r.role;total:=total+1;
end loop;
if total=0 then raise exception 'no accounts'; end if;
raise notice 'total %',total;
end $$;
rollback;
