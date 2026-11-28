create table private.learning_deferred_link_circles (
  circle_id uuid primary key references public.circles(id) on delete cascade
);
alter table private.learning_deferred_link_circles enable row level security;
revoke all on private.learning_deferred_link_circles from public,anon,authenticated,service_role;

create function private.learning_can_book_before_link(s private.learning_slots) returns boolean
language sql stable set search_path='' as $$
  select s.meeting_provider in ('google_meet','zoom') and exists (
    select 1 from private.learning_deferred_link_circles c where c.circle_id=s.circle_id
  );
$$;
revoke all on function private.learning_can_book_before_link(private.learning_slots) from public,anon,authenticated,service_role;

create function public.learning_slot_booking_policy(p_slot uuid,p_student uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('provider',s.meeting_provider,'before_link',private.learning_can_book_before_link(s))
  from private.learning_slots s
  where s.id=p_slot and s.cancelled_at is null and private.current_user_active()
    and private.learning_owner(p_student)
    and exists(select 1 from public.enrollments e where e.circle_id=s.circle_id and e.student_id=p_student
      and private.learning_eligible(e.id,s.ends_at));
$$;
revoke all on function public.learning_slot_booking_policy(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.learning_slot_booking_policy(uuid,uuid) to authenticated;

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
  if not private.learning_can_book_before_link(v_slot) and not private.learning_slot_host_linked(v_slot) then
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
      'host_linked',private.learning_slot_host_linked(s),'before_link',private.learning_can_book_before_link(s),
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

create or replace function public.admin_learning_meeting_claim(p_provider text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_job jsonb;
begin
  update private.learning_slots set meeting_state='review'
  where meeting_provider=p_provider and meeting_state='creating' and meeting_retry_at<=now();
  with candidate as (
    select s.id,h.host_email,coalesce(co.title,c.name) course from private.learning_slots s
    join private.learning_meeting_hosts h on h.teacher_id=s.teacher_id and h.provider=p_provider
    join public.circles c on c.id=s.circle_id left join public.courses co on co.circle_id=c.id
    cross join private.learning_meeting_settings cfg
    -- Deferred slots can use the newly selected provider while no meeting exists.
    where cfg.singleton
      and h.provider=case
        when private.learning_can_book_before_link(s) and exists (
          select 1 from private.learning_meeting_hosts preferred
          where preferred.teacher_id=s.teacher_id and preferred.provider=cfg.default_provider
        ) then cfg.default_provider
        else s.meeting_provider
      end
      and s.meeting_state='pending' and s.meeting_retry_at<=now()
      and s.cancelled_at is null and s.ends_at>now() and private.teaches_circle_for(s.teacher_id,s.circle_id)
      and exists(select 1 from private.learning_bookings b where b.slot_id=s.id and b.cancelled_at is null
        and private.learning_eligible(b.enrollment_id,s.ends_at))
    order by s.starts_at limit 1 for update of s skip locked
  )
  update private.learning_slots s set meeting_provider=p_provider,meeting_state='creating',meeting_attempt=gen_random_uuid(),meeting_retry_at=now()+interval '2 minutes'
  from candidate c where s.id=c.id
  returning jsonb_build_object('id',s.id,'attempt',s.meeting_attempt,'provider',s.meeting_provider,
    'host',c.host_email,'course',c.course,'start',s.starts_at,'end',s.ends_at) into v_job;
  return v_job;
end;
$$;

create or replace function public.admin_learning_whatsapp_claim() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_job private.learning_whatsapp_jobs;
  v_slot private.learning_slots;
  v_contact record;
  v_course text;
  v_batch text;
begin
  perform pg_advisory_xact_lock(188,4);
  update private.learning_whatsapp_jobs set status='cancelled'
  where status in ('pending','sending') and expires_at<=now();
  if (select count(*) from private.learning_whatsapp_attempts where started_at>now()-interval '1 hour')>=60 then
    return null;
  end if;
  for v_job in select * from private.learning_whatsapp_jobs where status in ('pending','sending')
    and due_at<=now() and retry_at<=now() order by due_at,id limit 40 for update skip locked
  loop
    v_course := null;
    v_slot := null;
    if v_job.kind='subscription' then
      select s.course_name into v_course from private.learning_subscription_periods s
      where s.id=v_job.scope_id and private.learning_eligible(s.enrollment_id,now());
    else
      select * into v_slot from private.learning_slots where id=v_job.scope_id and cancelled_at is null and starts_at>now()
        and private.teaches_circle_for(teacher_id,circle_id);
      -- Keep reminders queued while a reserved lesson is waiting for its link.
      if v_slot.id is not null and private.learning_can_book_before_link(v_slot) and v_slot.meeting_url is null then
        update private.learning_whatsapp_jobs set retry_at=now()+interval '1 minute' where id=v_job.id;
        continue;
      end if;
      select c.name into v_course from public.circles c where c.id=v_slot.circle_id
        and not private.learning_onsite_conflict(v_slot.teacher_id,v_slot.starts_at,v_slot.ends_at)
        and exists(select 1 from private.learning_bookings b where b.slot_id=v_slot.id and b.cancelled_at is null
          and (v_job.student_id is null or b.student_id=v_job.student_id) and private.learning_eligible(b.enrollment_id,v_slot.ends_at));
    end if;
    select * into v_contact from private.learning_whatsapp_contact(v_job.student_id,v_slot.teacher_id);
    if v_course is null or v_contact.phone is null or (v_job.last_phone is not null and v_job.last_phone<>v_contact.phone) then
      update private.learning_whatsapp_jobs set status='cancelled' where id=v_job.id;
      continue;
    end if;
    v_batch := 'learn-'||md5(v_job.kind||v_job.scope_id::text||v_contact.profile_id::text);
    if exists(select 1 from private.learning_whatsapp_jobs j where j.batch_id=v_batch and j.id<>v_job.id and j.status='accepted') then
      update private.learning_whatsapp_jobs set status='cancelled' where id=v_job.id;
      continue;
    end if;
    if exists(select 1 from private.learning_whatsapp_jobs j where j.batch_id=v_batch and j.id<>v_job.id and j.status='sending')
      or (select count(*) from private.learning_whatsapp_attempts j where j.phone=v_contact.phone and j.started_at>now()-interval '1 hour')>=3
      or (select count(*) from private.learning_whatsapp_attempts j where j.phone=v_contact.phone and j.started_at>now()-interval '1 day')>=6 then
      update private.learning_whatsapp_jobs set retry_at=now()+interval '5 minutes' where id=v_job.id;
      continue;
    end if;
    update private.learning_whatsapp_jobs set status='sending',attempts=attempts+1,last_attempt=now(),last_phone=v_contact.phone,
      batch_id=v_batch,retry_at=now()+interval '10 minutes' where id=v_job.id;
    insert into private.learning_whatsapp_attempts(job_id,attempt,phone) values(v_job.id,v_job.attempts+1,v_contact.phone);
    return jsonb_build_object('id',v_job.id,'phone',v_contact.phone,'timezone',v_contact.timezone,'batch',v_batch,
      'attempt',v_job.attempts+1,'kind',v_job.kind,'course',v_course,'start',v_slot.starts_at);
  end loop;
  return null;
end;
$$;

notify pgrst,'reload schema';
