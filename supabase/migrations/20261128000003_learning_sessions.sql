create table private.learning_slots (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles(id) on delete cascade,
  teacher_id uuid not null references public.profiles(id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  capacity integer not null check (capacity between 1 and 40),
  cancelled_at timestamptz,
  teams_url text check (length(teams_url) <= 2048 and teams_url ~ '^https://(teams[.]microsoft[.]com|teams[.]live[.]com)/(l/meetup-join/|meet/)'),
  teams_retry_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index learning_slots_circle_start on private.learning_slots(circle_id, starts_at) where cancelled_at is null;
create index learning_slots_teacher_start on private.learning_slots(teacher_id, starts_at) where cancelled_at is null;

create table private.learning_bookings (
  slot_id uuid not null references private.learning_slots(id) on delete cascade,
  enrollment_id uuid not null references public.enrollments(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  booked_by uuid not null,
  booked_at timestamptz not null default now(),
  cancelled_at timestamptz,
  primary key (slot_id, student_id)
);
create index learning_bookings_student on private.learning_bookings(student_id) where cancelled_at is null;

create table private.learning_teams_hosts (
  teacher_id uuid primary key references public.profiles(id),
  entra_user_id uuid not null unique
);

alter table private.learning_slots enable row level security;
alter table private.learning_bookings enable row level security;
alter table private.learning_teams_hosts enable row level security;
revoke all on private.learning_slots, private.learning_bookings, private.learning_teams_hosts from public, anon, authenticated, service_role;

create function private.learning_owner(p_student uuid) returns boolean
language sql stable set search_path = '' as $$
  select exists (select 1 from public.students s where s.id=p_student and
    (s.profile_id=(select auth.uid()) or exists (
      select 1 from public.guardian_students g where g.student_id=s.id and g.guardian_id=(select auth.uid())
    )));
$$;

create function private.learning_eligible(p_enrollment uuid, p_at timestamptz) returns boolean
language sql stable set search_path = '' as $$
  select exists (
    select 1 from public.enrollments e
    join public.students s on s.id=e.student_id and s.status='active'
    join public.circles c on c.id=e.circle_id and c.active
    join private.learning_subscription_periods p on p.enrollment_id=e.id
    where e.id=p_enrollment and e.status='active'
      and (now() at time zone 'Africa/Cairo')::date >= p.period_start
      and (p_at at time zone 'Africa/Cairo')::date < p.period_end
  );
$$;

create function private.learning_onsite_conflict(p_teacher uuid, p_start timestamptz, p_end timestamptz) returns boolean
language sql stable set search_path = '' as $$
  select exists (
    select 1 from public.circle_teachers ct
    join public.circles c on c.id=ct.circle_id and c.active and c.delivery_mode in ('in_person','hybrid')
    join public.centers ce on ce.id=c.center_id
    join public.circle_schedule_slots s on s.circle_id=c.id and s.start_time is not null
    cross join lateral (values ((p_start at time zone ce.timezone)::date), ((p_end at time zone ce.timezone)::date)) d(day)
    where ct.user_id=p_teacher and d.day between ct.valid_from and coalesce(ct.valid_to, 'infinity'::date)
      and d.day between s.valid_from and coalesce(s.valid_to, 'infinity'::date)
      and s.weekday=extract(isodow from d.day)
      and (d.day+s.start_time) at time zone ce.timezone < p_end
      and (d.day+s.end_time) at time zone ce.timezone > p_start
  );
$$;

create function public.learning_publish_slots(
  p_circle uuid, p_local timestamp, p_timezone text, p_minutes integer, p_capacity integer, p_weeks integer, p_teams_url text
) returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_teacher uuid := (select auth.uid());
  v_url text := nullif(btrim(p_teams_url), '');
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
    or (p_weeks > 1 and v_url is not null) then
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
    insert into private.learning_slots(circle_id,teacher_id,starts_at,ends_at,capacity,teams_url)
    values(p_circle,v_teacher,v_start,v_end,p_capacity,v_url);
  end loop;
  return p_weeks;
end;
$$;

create function public.learning_book(p_slot uuid, p_student uuid) returns void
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
  perform 1 from public.students where id=p_student for update;
  select e.id into v_enrollment from public.enrollments e where e.student_id=p_student and e.circle_id=v_slot.circle_id and e.status='active'
    and private.learning_eligible(e.id,v_slot.ends_at);
  if v_enrollment is null then raise exception 'learning_subscription_required'; end if;
  if exists(select 1 from private.learning_bookings b where b.slot_id=p_slot and b.student_id=p_student and b.cancelled_at is null) then return; end if;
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

create function public.learning_manage_slot(p_slot uuid, p_student uuid, p_action text, p_url text)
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
    when 'teams_url' then
      if nullif(btrim(p_url),'') is null then raise exception 'learning_invalid'; end if;
      update private.learning_slots set teams_url=btrim(p_url) where id=p_slot;
    else raise exception 'learning_invalid';
  end case;
end;
$$;

create function public.learning_schedule() returns jsonb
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
      'cancelled',s.cancelled_at is not null, 'capacity',s.capacity,'spots',greatest(0,s.capacity-counts.taken),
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

create function public.admin_learning_teams_claim() returns jsonb
language sql security definer set search_path = '' as $$
  with candidate as (
    select s.id,h.entra_user_id,c.name from private.learning_slots s
    join private.learning_teams_hosts h on h.teacher_id=s.teacher_id join public.circles c on c.id=s.circle_id
    where s.teams_url is null and s.cancelled_at is null and s.ends_at>now() and s.teams_retry_at<=now()
      and private.teaches_circle_for(s.teacher_id,s.circle_id)
      and exists(select 1 from private.learning_bookings b where b.slot_id=s.id and b.cancelled_at is null
        and private.learning_eligible(b.enrollment_id,s.ends_at))
    order by s.starts_at limit 1 for update of s skip locked
  )
  update private.learning_slots s set teams_retry_at=now()+interval '5 minutes' from candidate c where s.id=c.id
  returning jsonb_build_object('id',s.id,'host',c.entra_user_id,'start',s.starts_at,'end',s.ends_at,'course',c.name);
$$;

create function public.admin_learning_teams_finish(p_slot uuid,p_url text) returns void
language sql security definer set search_path = '' as $$
  update private.learning_slots set teams_url=p_url where id=p_slot and teams_url is null and cancelled_at is null;
$$;

revoke all on function private.learning_owner(uuid), private.learning_eligible(uuid,timestamptz),
  private.learning_onsite_conflict(uuid,timestamptz,timestamptz) from public,anon,authenticated,service_role;
revoke all on function public.learning_publish_slots(uuid,timestamp,text,integer,integer,integer,text),
  public.learning_book(uuid,uuid), public.learning_manage_slot(uuid,uuid,text,text), public.learning_schedule()
  from public,anon,authenticated,service_role;
grant execute on function public.learning_publish_slots(uuid,timestamp,text,integer,integer,integer,text),
  public.learning_book(uuid,uuid), public.learning_manage_slot(uuid,uuid,text,text), public.learning_schedule() to authenticated;
revoke all on function public.admin_learning_teams_claim(), public.admin_learning_teams_finish(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_learning_teams_claim(), public.admin_learning_teams_finish(uuid,text) to service_role;
notify pgrst, 'reload schema';
