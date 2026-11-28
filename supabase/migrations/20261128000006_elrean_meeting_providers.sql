create table private.learning_meeting_settings (
  singleton boolean primary key default true check(singleton),
  default_provider text not null check(default_provider in ('google_meet','zoom'))
);
insert into private.learning_meeting_settings(default_provider) values ('google_meet');

create table private.learning_meeting_hosts (
  provider text not null check(provider in ('google_meet','zoom')),
  teacher_id uuid not null references public.profiles(id),
  host_email text not null check(length(host_email)<=254 and host_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
  primary key(provider,teacher_id),
  unique(provider,host_email)
);
alter table private.learning_meeting_settings enable row level security;
alter table private.learning_meeting_hosts enable row level security;
revoke all on private.learning_meeting_settings,private.learning_meeting_hosts from public,anon,authenticated,service_role;

alter table private.learning_slots
  add column meeting_provider text not null default 'teams' check(meeting_provider in ('teams','google_meet','zoom')),
  add column meeting_state text not null default 'pending' check(meeting_state in ('pending','creating','review','ready')),
  add column meeting_url text,
  add column meeting_ref text,
  add column meeting_attempt uuid,
  add column meeting_retry_at timestamptz not null default now(),
  add constraint learning_meeting_url_provider check(meeting_url is null or (length(meeting_url)<=2048 and (
    (meeting_provider='google_meet' and meeting_url ~ '^https://meet[.]google[.]com/[a-z]{3}-[a-z]{4}-[a-z]{3}$')
    or (meeting_provider='zoom' and meeting_url ~ '^https://([a-zA-Z0-9-]+[.])*zoom[.]us/j/[0-9]+([?]|$)')
  )));
create index learning_slots_room_due on private.learning_slots(meeting_provider,meeting_retry_at,starts_at)
  where meeting_state='pending' and cancelled_at is null;

create function private.learning_assign_provider() returns trigger
language plpgsql set search_path='' as $$
begin
  select default_provider into new.meeting_provider from private.learning_meeting_settings where singleton;
  return new;
end;
$$;
create trigger learning_assign_provider before insert on private.learning_slots for each row execute function private.learning_assign_provider();
revoke all on function private.learning_assign_provider() from public,anon,authenticated,service_role;

create function private.learning_slot_host_linked(s private.learning_slots) returns boolean
language sql stable set search_path='' as $$
  select coalesce(s.meeting_url,s.teams_url) is not null or
    (s.meeting_provider='teams' and exists(select 1 from private.learning_teams_hosts h where h.teacher_id=s.teacher_id)) or
    exists(select 1 from private.learning_meeting_hosts h where h.teacher_id=s.teacher_id and h.provider=s.meeting_provider);
$$;
revoke all on function private.learning_slot_host_linked(private.learning_slots) from public,anon,authenticated,service_role;

create or replace function public.learning_book(p_slot uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_slot private.learning_slots;
  v_enrollment uuid;
begin
  if not private.current_user_active() or not private.learning_owner(p_student) then
    raise exception using errcode='42501', message='learning_forbidden';
  end if;
  select * into v_slot from private.learning_slots s where s.id=p_slot for update;
  if not found or v_slot.cancelled_at is not null or not private.teaches_circle_for(v_slot.teacher_id,v_slot.circle_id) then
    raise exception 'learning_unavailable';
  end if;
  perform pg_advisory_xact_lock(187,hashtext(v_slot.teacher_id::text));
  perform 1 from public.students where id=p_student for update;
  select e.id into v_enrollment from public.enrollments e where e.student_id=p_student and e.circle_id=v_slot.circle_id and e.status='active'
    and private.learning_eligible(e.id,v_slot.ends_at);
  if v_enrollment is null then raise exception 'learning_subscription_required'; end if;
  if exists(select 1 from private.learning_bookings b where b.slot_id=p_slot and b.student_id=p_student and b.cancelled_at is null) then return; end if;
  if not private.learning_slot_host_linked(v_slot) then
    raise exception 'learning_provider_unavailable';
  end if;
  if v_slot.starts_at<now()+interval '15 minutes' or private.learning_onsite_conflict(v_slot.teacher_id,v_slot.starts_at,v_slot.ends_at)
    or (select count(*) from private.learning_bookings b where b.slot_id=p_slot and b.cancelled_at is null)>=v_slot.capacity then
    raise exception 'learning_unavailable';
  end if;
  if exists(select 1 from private.learning_bookings b join private.learning_slots s on s.id=b.slot_id
    where b.student_id=p_student and b.cancelled_at is null and s.cancelled_at is null
      and s.starts_at<v_slot.ends_at and s.ends_at>v_slot.starts_at) then
    raise exception 'learning_conflict';
  end if;
  insert into private.learning_bookings(slot_id,enrollment_id,student_id,booked_by)
  values(p_slot,v_enrollment,p_student,(select auth.uid()))
  on conflict (slot_id,student_id) do update set cancelled_at=null, enrollment_id=excluded.enrollment_id,
    booked_by=excluded.booked_by, booked_at=now();
end;
$$;

create or replace function public.learning_schedule() returns jsonb
language sql stable security definer set search_path = '' as $$
  with actor as (select auth.uid() as id where private.current_user_active()),
  teacher_circles as (
    select distinct c.id,c.name from actor a join public.circle_teachers t on t.user_id=a.id
    join public.circles c on c.id=t.circle_id where private.teaches_circle_for(a.id,c.id)
  ),
  learners as (
    select e.id as enrollment_id,e.circle_id,e.student_id,p.full_name
    from actor a join public.students st on private.learning_owner(st.id)
    join public.profiles p on p.id=st.profile_id join public.enrollments e on e.student_id=st.id and e.status='active'
  )
  select jsonb_build_object(
    'provider',(select default_provider from private.learning_meeting_settings where singleton),
    'host_linked', exists(select 1 from actor a join private.learning_meeting_hosts h on h.teacher_id=a.id
      join private.learning_meeting_settings cfg on cfg.default_provider=h.provider and cfg.singleton),
    'circles', coalesce((select jsonb_agg(to_jsonb(t) order by t.name) from teacher_circles t),'[]'),
    'teaching', coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'course',c.name,'start',s.starts_at,'end',s.ends_at,
      'capacity',s.capacity,'url',case when s.cancelled_at is null and s.starts_at<=now()+interval '15 minutes' then coalesce(s.meeting_url,s.teams_url) end,
      'has_link',coalesce(s.meeting_url,s.teams_url) is not null,'provider',s.meeting_provider,'meeting_state',s.meeting_state,'cancelled',s.cancelled_at is not null,
      'students',coalesce((select jsonb_agg(jsonb_build_object('id',b.student_id,'name',p.full_name) order by p.full_name)
        from private.learning_bookings b join public.students st on st.id=b.student_id join public.profiles p on p.id=st.profile_id
        where b.slot_id=s.id and b.cancelled_at is null and private.learning_eligible(b.enrollment_id,s.ends_at)), '[]'))
      order by s.starts_at)
      from actor a join private.learning_slots s on s.teacher_id=a.id and s.ends_at>now()
      join teacher_circles c on c.id=s.circle_id),'[]'),
    'learning', coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'course',c.name,'teacher',t.full_name,'start',s.starts_at,
      'end',s.ends_at,'student_id',l.student_id,'student',l.full_name,'booked',b.slot_id is not null,
      'cancelled',s.cancelled_at is not null,
      'has_link',coalesce(s.meeting_url,s.teams_url) is not null,'provider',s.meeting_provider,'meeting_state',s.meeting_state,
      'host_linked',private.learning_slot_host_linked(s),
      'capacity',s.capacity,'spots',greatest(0,s.capacity-counts.taken),
      'url',case when b.slot_id is not null and s.cancelled_at is null and s.starts_at<=now()+interval '15 minutes'
        and private.learning_eligible(l.enrollment_id,s.ends_at) then coalesce(s.meeting_url,s.teams_url) end)
      order by s.starts_at,l.student_id)
      from learners l join private.learning_slots s on s.circle_id=l.circle_id and s.ends_at>now()
      join public.circles c on c.id=s.circle_id join public.profiles t on t.id=s.teacher_id
      cross join lateral (select count(*) taken from private.learning_bookings taken where taken.slot_id=s.id and taken.cancelled_at is null) counts
      left join private.learning_bookings b on b.slot_id=s.id and b.student_id=l.student_id and b.cancelled_at is null
      where b.slot_id is not null or (s.cancelled_at is null and s.starts_at>=now()+interval '15 minutes' and counts.taken<s.capacity
        and private.teaches_circle_for(s.teacher_id,s.circle_id) and private.learning_eligible(l.enrollment_id,s.ends_at))),'[]')
  );
$$;

create function public.learning_meeting_settings() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  return jsonb_build_object('provider',(select default_provider from private.learning_meeting_settings where singleton),
    'teachers',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.full_name,'google_meet',g.host_email,'zoom',z.host_email)
       order by p.full_name,p.id)
     from public.profiles p
     left join private.learning_meeting_hosts g on g.teacher_id=p.id and g.provider='google_meet'
     left join private.learning_meeting_hosts z on z.teacher_id=p.id and z.provider='zoom'
     where p.active and p.archived_at is null and exists(select 1 from public.center_memberships m
       where m.user_id=p.id and m.role='teacher' and m.active)), '[]'),
    'review_count',(select count(*) from private.learning_slots s where s.meeting_state='review'
      and s.cancelled_at is null and s.starts_at>now()));
end;
$$;

create function public.learning_set_meeting_provider(p_provider text) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  update private.learning_meeting_settings set default_provider=p_provider where singleton;
end;
$$;

create function public.learning_link_meeting_host(p_provider text,p_teacher uuid,p_email text) returns void
language plpgsql security definer set search_path='' as $$
declare v_email text := lower(btrim(p_email));
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  if not exists(select 1 from public.center_memberships m join public.profiles p on p.id=m.user_id and p.active and p.archived_at is null
    where m.user_id=p_teacher and m.role='teacher' and m.active) then raise exception 'learning_invalid'; end if;
  perform pg_advisory_xact_lock(187,hashtext(p_teacher::text));
  if exists(select 1 from private.learning_meeting_hosts h where h.teacher_id=p_teacher and h.provider=p_provider and h.host_email<>v_email)
    and exists(select 1 from private.learning_slots s join private.learning_bookings b on b.slot_id=s.id
      where s.teacher_id=p_teacher and s.meeting_provider=p_provider and s.cancelled_at is null and s.ends_at>now() and b.cancelled_at is null) then
    raise exception 'learning_host_has_bookings';
  end if;
  insert into private.learning_meeting_hosts(provider,teacher_id,host_email) values(p_provider,p_teacher,v_email)
    on conflict(provider,teacher_id) do update set host_email=excluded.host_email;
exception when unique_violation then raise exception 'learning_host_in_use';
end;
$$;

create function public.admin_learning_meeting_claim(p_provider text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_job jsonb;
begin
  update private.learning_slots set meeting_state='review'
  where meeting_provider=p_provider and meeting_state='creating' and meeting_retry_at<=now();
  with candidate as (
    select s.id,h.host_email,coalesce(co.title,c.name) course from private.learning_slots s
    join private.learning_meeting_hosts h on h.teacher_id=s.teacher_id and h.provider=s.meeting_provider
    join public.circles c on c.id=s.circle_id left join public.courses co on co.circle_id=c.id
    where s.meeting_provider=p_provider and s.meeting_state='pending' and s.meeting_retry_at<=now()
      and s.cancelled_at is null and s.ends_at>now() and private.teaches_circle_for(s.teacher_id,s.circle_id)
      and exists(select 1 from private.learning_bookings b where b.slot_id=s.id and b.cancelled_at is null
        and private.learning_eligible(b.enrollment_id,s.ends_at))
    order by s.starts_at limit 1 for update of s skip locked
  )
  update private.learning_slots s set meeting_state='creating',meeting_attempt=gen_random_uuid(),meeting_retry_at=now()+interval '2 minutes'
  from candidate c where s.id=c.id
  returning jsonb_build_object('id',s.id,'attempt',s.meeting_attempt,'provider',s.meeting_provider,
    'host',c.host_email,'course',c.course,'start',s.starts_at,'end',s.ends_at) into v_job;
  return v_job;
end;
$$;

create function public.admin_learning_meeting_finish(p_id uuid,p_attempt uuid,p_status text,p_url text,p_ref text) returns void
language sql security definer set search_path='' as $$
  update private.learning_slots set meeting_state=case when p_status='retry' then 'pending' else p_status end,
    meeting_url=case when p_status='ready' then p_url end,meeting_ref=case when p_status='ready' then p_ref end,
    meeting_retry_at=now()+interval '5 minutes'
  where id=p_id and meeting_attempt=p_attempt and meeting_state='creating' and cancelled_at is null
    and (p_status in ('retry','review') or (p_status='ready' and p_url is not null and p_ref is not null));
$$;

revoke all on function public.learning_meeting_settings(),public.learning_set_meeting_provider(text),
  public.learning_link_meeting_host(text,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.learning_meeting_settings(),public.learning_set_meeting_provider(text),
  public.learning_link_meeting_host(text,uuid,text) to authenticated;
revoke all on function public.admin_learning_meeting_claim(text),public.admin_learning_meeting_finish(uuid,uuid,text,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.admin_learning_meeting_claim(text),public.admin_learning_meeting_finish(uuid,uuid,text,text,text) to service_role;
create or replace function public.admin_learning_teams_claim() returns jsonb
language sql security definer set search_path = '' as $$
  with candidate as (
    select s.id,h.entra_user_id,c.name from private.learning_slots s
    join private.learning_teams_hosts h on h.teacher_id=s.teacher_id join public.circles c on c.id=s.circle_id
    where s.meeting_provider='teams' and s.teams_url is null and s.cancelled_at is null and s.ends_at>now() and s.teams_retry_at<=now()
      and private.teaches_circle_for(s.teacher_id,s.circle_id)
      and exists(select 1 from private.learning_bookings b where b.slot_id=s.id and b.cancelled_at is null
        and private.learning_eligible(b.enrollment_id,s.ends_at))
    order by s.starts_at limit 1 for update of s skip locked
  )
  update private.learning_slots s set teams_retry_at=now()+interval '5 minutes' from candidate c where s.id=c.id
  returning jsonb_build_object('id',s.id,'host',c.entra_user_id,'start',s.starts_at,'end',s.ends_at,'course',c.name);
$$;

create function public.learning_slot_provider(p_slot uuid,p_student uuid) returns text
language sql stable security definer set search_path='' as $$
  select s.meeting_provider from private.learning_slots s
  join public.enrollments e on e.circle_id=s.circle_id and e.student_id=p_student and e.status='active'
  where s.id=p_slot and s.cancelled_at is null and private.current_user_active()
    and private.learning_owner(p_student) and private.learning_eligible(e.id,s.ends_at);
$$;
revoke all on function public.learning_slot_provider(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.learning_slot_provider(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
