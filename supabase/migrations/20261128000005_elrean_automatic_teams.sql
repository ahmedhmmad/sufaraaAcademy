-- Keep the existing RPC signatures during rolling deployment. Only the worker writes new room URLs.
create or replace function public.learning_publish_slots(
  p_circle uuid, p_local timestamp, p_timezone text, p_minutes integer, p_capacity integer, p_weeks integer, p_teams_url text
) returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_teacher uuid := (select auth.uid());
  v_local timestamp;
  v_start timestamptz;
  v_end timestamptz;
begin
  if not private.current_user_active() or not private.teaches_circle_for(v_teacher,p_circle) then
    raise exception using errcode='42501', message='learning_forbidden';
  end if;
  if p_local is null or not isfinite(p_local) or p_local not between (now() at time zone 'UTC')-interval '1 day' and (now() at time zone 'UTC')+interval '100 days'
    or p_minutes is null or p_minutes not between 15 and 240 or p_capacity is null or p_capacity not between 1 and 40
    or p_weeks is null or p_weeks not between 1 and 12
    or not exists(select 1 from pg_timezone_names where name=p_timezone)
    or nullif(btrim(p_teams_url), '') is not null then
    raise exception 'learning_invalid';
  end if;
  perform pg_advisory_xact_lock(187, hashtext(v_teacher::text));
  for i in 0..p_weeks-1 loop
    v_local := p_local + i * interval '7 days';
    v_start := v_local at time zone p_timezone;
    v_end := v_start + make_interval(mins => p_minutes);
    if (v_start at time zone p_timezone) <> v_local or v_start < now()+interval '15 minutes' then
      raise exception 'learning_invalid';
    end if;
    if exists(select 1 from private.learning_slots s where s.teacher_id=v_teacher and s.cancelled_at is null
      and s.starts_at<v_end and s.ends_at>v_start) or private.learning_onsite_conflict(v_teacher,v_start,v_end) then
      raise exception 'learning_conflict';
    end if;
    insert into private.learning_slots(circle_id,teacher_id,starts_at,ends_at,capacity)
    values(p_circle,v_teacher,v_start,v_end,p_capacity);
  end loop;
  return p_weeks;
end;
$$;

create or replace function public.learning_manage_slot(p_slot uuid, p_student uuid, p_action text, p_url text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_slot private.learning_slots;
begin
  select * into v_slot from private.learning_slots where id=p_slot for update;
  if not found or not private.current_user_active() or v_slot.starts_at<=now() or v_slot.cancelled_at is not null then
    raise exception 'learning_unavailable';
  end if;
  if p_action='cancel_booking' and private.learning_owner(p_student) then
    update private.learning_bookings set cancelled_at=now()
    where slot_id=p_slot and student_id=p_student and cancelled_at is null;
    return;
  end if;
  if v_slot.teacher_id is distinct from (select auth.uid()) or not private.teaches_circle_for(v_slot.teacher_id,v_slot.circle_id) then
    raise exception using errcode='42501', message='learning_forbidden';
  end if;
  case p_action
    when 'cancel_slot' then update private.learning_slots set cancelled_at=now() where id=p_slot;
    else raise exception 'learning_invalid';
  end case;
end;
$$;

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
  if v_slot.teams_url is null and not exists(select 1 from private.learning_teams_hosts h where h.teacher_id=v_slot.teacher_id) then
    raise exception 'learning_teams_unavailable';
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
    'host_linked', exists(select 1 from actor a join private.learning_teams_hosts h on h.teacher_id=a.id),
    'circles', coalesce((select jsonb_agg(to_jsonb(t) order by t.name) from teacher_circles t),'[]'),
    'teaching', coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'course',c.name,'start',s.starts_at,'end',s.ends_at,
      'capacity',s.capacity,'url',case when s.cancelled_at is null and s.starts_at<=now()+interval '15 minutes' then s.teams_url end,
      'has_link',s.teams_url is not null,'cancelled',s.cancelled_at is not null,
      'students',coalesce((select jsonb_agg(jsonb_build_object('id',b.student_id,'name',p.full_name) order by p.full_name)
        from private.learning_bookings b join public.students st on st.id=b.student_id join public.profiles p on p.id=st.profile_id
        where b.slot_id=s.id and b.cancelled_at is null and private.learning_eligible(b.enrollment_id,s.ends_at)), '[]'))
      order by s.starts_at)
      from actor a join private.learning_slots s on s.teacher_id=a.id and s.ends_at>now()
      join teacher_circles c on c.id=s.circle_id),'[]'),
    'learning', coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'course',c.name,'teacher',t.full_name,'start',s.starts_at,
      'end',s.ends_at,'student_id',l.student_id,'student',l.full_name,'booked',b.slot_id is not null,
      'cancelled',s.cancelled_at is not null,
      'has_link',s.teams_url is not null,
      'host_linked',exists(select 1 from private.learning_teams_hosts h where h.teacher_id=s.teacher_id),
      'capacity',s.capacity,'spots',greatest(0,s.capacity-counts.taken),
      'url',case when b.slot_id is not null and s.cancelled_at is null and s.starts_at<=now()+interval '15 minutes'
        and private.learning_eligible(l.enrollment_id,s.ends_at) then s.teams_url end)
      order by s.starts_at,l.student_id)
      from learners l join private.learning_slots s on s.circle_id=l.circle_id and s.ends_at>now()
      join public.circles c on c.id=s.circle_id join public.profiles t on t.id=s.teacher_id
      cross join lateral (select count(*) taken from private.learning_bookings taken where taken.slot_id=s.id and taken.cancelled_at is null) counts
      left join private.learning_bookings b on b.slot_id=s.id and b.student_id=l.student_id and b.cancelled_at is null
      where b.slot_id is not null or (s.cancelled_at is null and s.starts_at>=now()+interval '15 minutes' and counts.taken<s.capacity
        and private.teaches_circle_for(s.teacher_id,s.circle_id) and private.learning_eligible(l.enrollment_id,s.ends_at))),'[]')
  );
$$;

create function public.learning_teams_settings() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.full_name,'host',h.entra_user_id) order by p.full_name,p.id)
    from public.profiles p left join private.learning_teams_hosts h on h.teacher_id=p.id
    where p.active and p.archived_at is null and exists (
      select 1 from public.center_memberships m where m.user_id=p.id and m.role='teacher' and m.active)), '[]');
end;
$$;

create function public.learning_teams_link_host(p_teacher uuid,p_host uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  if p_host is null or not exists(select 1 from public.center_memberships m
    join public.profiles p on p.id=m.user_id and p.active and p.archived_at is null
    where m.user_id=p_teacher and m.role='teacher' and m.active) then
    raise exception 'learning_invalid';
  end if;
  perform pg_advisory_xact_lock(187,hashtext(p_teacher::text));
  if exists(select 1 from private.learning_teams_hosts h where h.teacher_id=p_teacher and h.entra_user_id<>p_host)
    and exists(select 1 from private.learning_slots s join private.learning_bookings b on b.slot_id=s.id
      where s.teacher_id=p_teacher and s.cancelled_at is null and s.ends_at>now() and b.cancelled_at is null) then
    raise exception 'learning_host_has_bookings';
  end if;
  insert into private.learning_teams_hosts(teacher_id,entra_user_id) values(p_teacher,p_host)
    on conflict(teacher_id) do update set entra_user_id=excluded.entra_user_id;
exception when unique_violation then
  raise exception 'learning_host_in_use';
end;
$$;

revoke all on function public.learning_teams_settings(),public.learning_teams_link_host(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.learning_teams_settings(),public.learning_teams_link_host(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
