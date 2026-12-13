-- Rollback-only regression test. Run as postgres with ON_ERROR_STOP.
begin;
do $$
declare c uuid; other uuid; sender uuid; ids jsonb; r record; n uuid; k int; total int:=0;
begin
for r in with roles as (select role::text role,user_id from user_global_roles union all select role::text,user_id from center_memberships where active union all select account_kind::text,id from profiles where account_kind in ('student','guardian')) select distinct on (role) role,user_id from roles join profiles p on p.id=user_id where active and not must_change_password order by role,user_id loop
perform set_config('request.jwt.claim.sub',r.user_id::text,true);
perform set_config('request.jwt.claims',json_build_object('sub',r.user_id,'role','authenticated','aal','aal2')::text,true);
k:=public.unread_notification_count();
select id into sender from profiles where active and id<>r.user_id limit 1;
insert into conversations(subject,created_by) values ('Test subject',sender) returning id into c;
insert into conversation_participants(conversation_id,user_id) values (c,sender),(c,r.user_id);
insert into messages(conversation_id,sender_id,body) values (c,sender,'First');
insert into messages(conversation_id,sender_id,body) values (c,sender,'Second');
insert into conversations(subject,created_by) values ('Other',sender) returning id into other;
insert into conversation_participants(conversation_id,user_id) values(other,sender),(other,r.user_id);
insert into messages(conversation_id,sender_id,body) values (other,sender,'Third'),(c,r.user_id,'Reply');
if public.unread_notification_count()<>k+3 then raise exception 'initial count %',r.role; end if;
select id into n from notifications where user_id=r.user_id and entity_id=c limit 1;
if total%2=0 then perform public.open_mobile_notification(n); end if;
ids:=public.get_conversation(c)->'notification_ids';
if jsonb_array_length(ids) is distinct from 2 or not (ids ? n::text) or
  (select count(*) from notifications where user_id=r.user_id and entity_id=c and read_at is not null and ids ? id::text)<>2
  or public.unread_notification_count()<>k+1
  or not exists(select from notifications where user_id=sender and entity_id=c and read_at is null)
  or not exists(select from notifications where user_id=r.user_id and entity_id=other and read_at is null)
  then raise exception 'isolation %',r.role;end if;
perform public.get_conversation(c);
insert into messages(conversation_id,sender_id,body) values(c,sender,'Later');
if public.unread_notification_count()<>k+2 then raise exception 'later message %',r.role; end if;
raise notice 'PASS %',r.role;total:=total+1;
end loop;
if total=0 then raise exception 'no accounts'; end if;
raise notice 'total %',total;
end $$;
rollback;
