create function private.learning_publish_slots_for(
  p_teacher uuid,
  p_circle uuid, p_local timestamp, p_timezone text, p_minutes integer, p_capacity integer, p_weeks integer, p_teams_url text
) returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_local timestamp;
  v_start timestamptz;
  v_end timestamptz;
begin
  if not private.current_user_active() or not private.teaches_circle_for(p_teacher,p_circle) then
    raise exception using errcode='42501', message='learning_forbidden';
  end if;
  if p_local is null or not isfinite(p_local) or p_local not between (now() at time zone 'UTC')-interval '1 day' and (now() at time zone 'UTC')+interval '100 days'
    or p_minutes is null or p_minutes not between 15 and 240 or p_capacity is null or p_capacity not between 1 and 40
    or p_weeks is null or p_weeks not between 1 and 12
    or not exists(select 1 from pg_timezone_names where name=p_timezone)
    or nullif(btrim(p_teams_url), '') is not null then
    raise exception 'learning_invalid';
  end if;
  perform pg_advisory_xact_lock(187, hashtext(p_teacher::text));
  for i in 0..p_weeks-1 loop
    v_local := p_local + i * interval '7 days';
    v_start := v_local at time zone p_timezone;
    v_end := v_start + make_interval(mins => p_minutes);
    if (v_start at time zone p_timezone) <> v_local or v_start < now()+interval '15 minutes' then
      raise exception 'learning_invalid';
    end if;
    if exists(select 1 from private.learning_slots s where s.teacher_id=p_teacher and s.cancelled_at is null
      and s.starts_at<v_end and s.ends_at>v_start) or private.learning_onsite_conflict(p_teacher,v_start,v_end) then
      raise exception 'learning_conflict';
    end if;
    insert into private.learning_slots(circle_id,teacher_id,starts_at,ends_at,capacity)
    values(p_circle,p_teacher,v_start,v_end,p_capacity);
  end loop;
  return p_weeks;
end;
$$;

create or replace function public.learning_publish_slots(
  p_circle uuid,p_local timestamp,p_timezone text,p_minutes integer,p_capacity integer,p_weeks integer,p_teams_url text
) returns integer language sql security definer set search_path='' as $$
  select private.learning_publish_slots_for((select auth.uid()),p_circle,p_local,p_timezone,p_minutes,p_capacity,p_weeks,p_teams_url);
$$;

create function private.learning_can_manage_schedule(p_circle uuid) returns boolean
language sql stable set search_path='' as $$
  select coalesce(private.has_permission('settings.manage',null),false) and exists
    (select 1 from public.circles c where c.id=p_circle and c.active
      and private.has_permission('circles.manage',c.center_id,c.type));
$$;

create function public.learning_admin_publish_slots(p_circle uuid,p_teacher uuid,p_local timestamp,p_timezone text,
  p_minutes integer,p_capacity integer,p_weeks integer) returns integer
language plpgsql security definer set search_path='' as $$
begin
  if not private.current_user_active() or not private.learning_can_manage_schedule(p_circle) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  return private.learning_publish_slots_for(p_teacher,p_circle,p_local,p_timezone,p_minutes,p_capacity,p_weeks,null);
end;
$$;

create function public.learning_reschedule_slot(p_slot uuid,p_local timestamp,p_timezone text,p_minutes int,p_expected timestamptz,p_expected_end timestamptz)
returns void
language plpgsql security definer set search_path='' as $$
declare
  v_slot private.learning_slots;
  v_start timestamptz;
  v_end timestamptz;
  v_booked boolean;
begin
  select * into v_slot from private.learning_slots where id=p_slot for update;
  if not found or not private.current_user_active() or not (
    (v_slot.teacher_id=(select auth.uid()) and private.teaches_circle_for(v_slot.teacher_id,v_slot.circle_id))
    or private.learning_can_manage_schedule(v_slot.circle_id)) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  if v_slot.cancelled_at is not null or v_slot.starts_at<=now() or v_slot.starts_at is distinct from p_expected
    or v_slot.ends_at is distinct from p_expected_end or not private.teaches_circle_for(v_slot.teacher_id,v_slot.circle_id) then
    raise exception 'learning_schedule_changed';
  end if;
  if p_local is null or not isfinite(p_local) or p_local not between (now() at time zone 'UTC')-interval '1 day' and (now() at time zone 'UTC')+interval '184 days'
    or not exists(select 1 from pg_timezone_names where name=p_timezone) or p_minutes is null or p_minutes not between 15 and 240 then
    raise exception 'learning_invalid';
  end if;
  v_start := p_local at time zone p_timezone;
  v_end := v_start+make_interval(mins=>p_minutes);
  if (v_start at time zone p_timezone)<>p_local or v_start<now()+interval '15 minutes' then raise exception 'learning_invalid'; end if;
  if v_start=v_slot.starts_at and v_end=v_slot.ends_at then return; end if;
  if v_slot.meeting_provider='teams' or v_slot.meeting_url is not null or v_slot.teams_url is not null or v_slot.meeting_state<>'pending' then
    raise exception 'learning_reschedule_linked';
  end if;
  perform pg_advisory_xact_lock(187,hashtext(v_slot.teacher_id::text));
  if private.learning_onsite_conflict(v_slot.teacher_id,v_start,v_end) or exists
    (select 1 from private.learning_slots s where s.teacher_id=v_slot.teacher_id and s.id<>p_slot
      and s.cancelled_at is null and s.starts_at<v_end and s.ends_at>v_start) then
    raise exception 'learning_conflict';
  end if;
  -- Serialize against another booking operation for the students whose bookings will move.
  perform st.id from public.students st join private.learning_bookings b on b.student_id=st.id
    where b.slot_id=p_slot and b.cancelled_at is null order by st.id for update of st;
  v_booked := found;
  if v_booked and (v_start<now()+interval '1 hour' or exists(
    select 1 from private.learning_bookings b
    where b.slot_id=p_slot and b.cancelled_at is null and (
      not private.learning_eligible(b.enrollment_id,v_end) or exists(
        select 1 from private.learning_bookings other join private.learning_slots s on s.id=other.slot_id
        where other.student_id=b.student_id and s.id<>p_slot and other.cancelled_at is null
          and s.cancelled_at is null and s.starts_at<v_end and s.ends_at>v_start)))) then
    raise exception 'learning_reschedule_bookings';
  end if;

  -- A handed-off reminder cannot be recalled. Leave its existing appointment intact.
  perform pg_advisory_xact_lock(188,4);
  if exists(select 1 from private.learning_whatsapp_jobs j where j.scope_id=p_slot and j.kind in ('teacher_hour','student_hour','manual')
      and (j.attempts>0 or j.status in ('sending','accepted'))) then
    raise exception 'learning_reschedule_reminded';
  end if;

  update private.learning_slots set starts_at=v_start,ends_at=v_end where id=p_slot;
  update private.learning_whatsapp_jobs set status='cancelled'
  where scope_id=p_slot and kind in ('teacher_hour','student_hour','manual') and status='pending';
  if v_booked then
    insert into private.learning_whatsapp_jobs(kind,scope_id,student_id,due_at,expires_at)
    select r.kind,p_slot,r.student_id,v_start-interval '1 hour',v_start-interval '10 minutes'
    from (select 'teacher_hour'::text as kind,null::uuid as student_id
      union all
      select 'student_hour',b.student_id from private.learning_bookings b where b.slot_id=p_slot and b.cancelled_at is null) r
    on conflict(kind,scope_id,student_id) do update
      set due_at=excluded.due_at,expires_at=excluded.expires_at,status='pending',retry_at=now();
  end if;
end;
$$;

create function public.learning_admin_schedule(p_circle uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false)
    or (p_circle is not null and not private.learning_can_manage_schedule(p_circle)) then
    raise exception using errcode='42501',message='learning_forbidden';
  end if;
  return jsonb_build_object(
    'circles',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'center',ce.name) order by c.name,ce.name)
      from public.circles c join public.centers ce on ce.id=c.center_id and ce.active
      where c.active and c.delivery_mode in ('online','hybrid') and private.learning_can_manage_schedule(c.id)), '[]'),
    'teachers',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.full_name) order by p.full_name)
      from public.profiles p where p.active and private.teaches_circle_for(p.id,p_circle)), '[]'),
    'slots',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'start',s.starts_at,'end',s.ends_at,'teacher',p.full_name,
      'provider',s.meeting_provider,'capacity',s.capacity,'booked',(select count(*) from private.learning_bookings b where b.slot_id=s.id and b.cancelled_at is null),
      'has_link',coalesce(s.meeting_url,s.teams_url) is not null,'meeting_state',s.meeting_state)
      order by s.starts_at) from private.learning_slots s join public.profiles p on p.id=s.teacher_id
      where s.circle_id=p_circle and s.starts_at>now() and s.cancelled_at is null), '[]'));
end;
$$;

revoke all on function private.learning_publish_slots_for(uuid,uuid,timestamp,text,int,int,int,text),private.learning_can_manage_schedule(uuid)
  from public,anon,authenticated,service_role;
revoke all on function public.learning_admin_publish_slots(uuid,uuid,timestamp,text,int,int,int),
  public.learning_reschedule_slot(uuid,timestamp,text,int,timestamptz,timestamptz),public.learning_admin_schedule(uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.learning_admin_publish_slots(uuid,uuid,timestamp,text,int,int,int),
  public.learning_reschedule_slot(uuid,timestamp,text,int,timestamptz,timestamptz),public.learning_admin_schedule(uuid) to authenticated;
notify pgrst,'reload schema';
