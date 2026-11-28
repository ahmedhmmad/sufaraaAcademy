create table private.learning_whatsapp_preferences (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  phone text not null,
  timezone text not null,
  opted_in_at timestamptz not null default now(),
  opted_out_at timestamptz
);

create table private.learning_whatsapp_jobs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('subscription','teacher_hour','student_hour','manual')),
  scope_id uuid not null,
  student_id uuid,
  due_at timestamptz not null,
  expires_at timestamptz not null,
  status text not null default 'pending' check(status in ('pending','sending','accepted','failed','cancelled')),
  attempts integer not null default 0,
  last_attempt timestamptz,
  last_phone text,
  batch_id text,
  retry_at timestamptz not null default now(),
  unique nulls not distinct (kind,scope_id,student_id)
);
create index learning_whatsapp_due on private.learning_whatsapp_jobs(due_at,retry_at) where status in ('pending','sending');
create table private.learning_whatsapp_attempts (
  job_id uuid not null references private.learning_whatsapp_jobs(id) on delete cascade,
  attempt integer not null,
  phone text not null,
  started_at timestamptz not null default now(),
  primary key(job_id,attempt)
);
create index learning_whatsapp_attempt_time on private.learning_whatsapp_attempts(started_at);
create index learning_whatsapp_attempt_phone on private.learning_whatsapp_attempts(phone,started_at);
alter table private.learning_whatsapp_preferences enable row level security;
alter table private.learning_whatsapp_jobs enable row level security;
alter table private.learning_whatsapp_attempts enable row level security;
revoke all on private.learning_whatsapp_preferences,private.learning_whatsapp_jobs,private.learning_whatsapp_attempts from public,anon,authenticated,service_role;

create function public.learning_whatsapp_preference(p_enabled boolean,p_timezone text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := (select auth.uid());
  v_phone text;
begin
  if not private.current_user_active() then raise exception using errcode='42501',message='learning_forbidden'; end if;
  select phone into v_phone from public.profiles where id=v_actor;
  if p_enabled is false then
    update private.learning_whatsapp_preferences set opted_out_at=now() where profile_id=v_actor;
  elsif p_enabled is true then
    if v_phone is null or not exists(select 1 from pg_timezone_names where name=p_timezone) then
      raise exception 'learning_phone_required';
    end if;
    insert into private.learning_whatsapp_preferences(profile_id,phone,timezone)
      values(v_actor,v_phone,p_timezone)
    on conflict(profile_id) do update set phone=excluded.phone,timezone=excluded.timezone,opted_in_at=now(),opted_out_at=null;
  end if;
  return jsonb_build_object('has_phone',v_phone is not null,'enabled',exists(
    select 1 from private.learning_whatsapp_preferences p where p.profile_id=v_actor and p.phone=v_phone and p.opted_out_at is null));
end;
$$;

create function private.learning_whatsapp_contact(p_student uuid,p_teacher uuid)
returns table(profile_id uuid, phone text, timezone text) language sql stable set search_path = '' as $$
  with contacts as (
    select p_teacher as id, true as preferred where p_student is null
    union all
    select p.id,true from public.students st join public.profiles p on p.id=st.profile_id
    where st.id=p_student and p.birth_date<=((now() at time zone 'Africa/Cairo')::date-interval '18 years')::date
    union all
    select g.guardian_id,g.is_primary from public.students st join public.profiles p on p.id=st.profile_id
    join public.guardian_students g on g.student_id=st.id
    where st.id=p_student and (p.birth_date is null or p.birth_date>((now() at time zone 'Africa/Cairo')::date-interval '18 years')::date)
  )
  select a.id,w.phone,w.timezone from contacts c join public.profiles a on a.id=c.id and a.active and a.archived_at is null
  join private.learning_whatsapp_preferences w on w.profile_id=a.id and w.phone=a.phone and w.opted_out_at is null
  where p_student is null or not private.guardian_wa_opted_out(p_student)
  order by c.preferred desc,a.id limit 1;
$$;

create function private.learning_subscription_whatsapp() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.enrollment_id is not null then
    insert into private.learning_whatsapp_jobs(kind,scope_id,student_id,due_at,expires_at)
    select 'subscription',new.id,e.student_id,now(),now()+interval '1 day' from public.enrollments e where e.id=new.enrollment_id
    on conflict do nothing;
  end if;
  return new;
end;
$$;
create trigger learning_subscription_whatsapp after insert on private.learning_subscription_periods
for each row execute function private.learning_subscription_whatsapp();

create function private.learning_booking_whatsapp() returns trigger
language plpgsql set search_path = '' as $$
declare v_start timestamptz;
begin
  if new.cancelled_at is not null then return new; end if;
  select starts_at into v_start from private.learning_slots where id=new.slot_id;
  if v_start-now()>=interval '1 hour' then
    insert into private.learning_whatsapp_jobs(kind,scope_id,student_id,due_at,expires_at)
    values ('teacher_hour',new.slot_id,null,v_start-interval '1 hour',v_start-interval '10 minutes'),
           ('student_hour',new.slot_id,new.student_id,v_start-interval '1 hour',v_start-interval '10 minutes')
    on conflict do nothing;
  end if;
  return new;
end;
$$;
create trigger learning_booking_whatsapp after insert or update of cancelled_at on private.learning_bookings
for each row execute function private.learning_booking_whatsapp();

create function public.learning_manual_reminder(p_slot uuid,p_student uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_slot private.learning_slots;
begin
  select * into v_slot from private.learning_slots where id=p_slot for update;
  if not found or not private.current_user_active() or v_slot.teacher_id is distinct from (select auth.uid())
    or not private.teaches_circle_for(v_slot.teacher_id,v_slot.circle_id) then
    raise exception using errcode='42501', message='learning_forbidden';
  end if;
  if v_slot.cancelled_at is not null or v_slot.starts_at-now() not between interval '15 minutes' and interval '24 hours'
    or v_slot.starts_at-now() between interval '45 minutes' and interval '75 minutes'
    or not exists(select 1 from private.learning_bookings b where b.slot_id=p_slot and b.student_id=p_student
      and b.cancelled_at is null and private.learning_eligible(b.enrollment_id,v_slot.ends_at))
    or not exists(select 1 from private.learning_whatsapp_contact(p_student,null)) then
    raise exception 'learning_reminder_unavailable';
  end if;
  insert into private.learning_whatsapp_jobs(kind,scope_id,student_id,due_at,expires_at)
  values('manual',p_slot,p_student,now(),least(v_slot.starts_at-interval '10 minutes',now()+interval '15 minutes'))
  on conflict do nothing;
  return found;
end;
$$;

create function public.admin_learning_whatsapp_claim() returns jsonb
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

create function public.admin_learning_whatsapp_finish(p_id uuid,p_attempt integer,p_status text) returns void
language sql security definer set search_path = '' as $$
  update private.learning_whatsapp_jobs set status=case when p_status='retry' and attempts>=3 then 'failed'
    when p_status='retry' then 'pending' else p_status end
  where id=p_id and attempts=p_attempt and status='sending' and p_status in ('accepted','retry','failed');
$$;

revoke all on function private.learning_whatsapp_contact(uuid,uuid),private.learning_subscription_whatsapp(),private.learning_booking_whatsapp()
from public,anon,authenticated,service_role;
revoke all on function public.learning_whatsapp_preference(boolean,text),public.learning_manual_reminder(uuid,uuid)
from public,anon,authenticated,service_role;
grant execute on function public.learning_whatsapp_preference(boolean,text),public.learning_manual_reminder(uuid,uuid) to authenticated;
revoke all on function public.admin_learning_whatsapp_claim(),public.admin_learning_whatsapp_finish(uuid,integer,text)
from public,anon,authenticated,service_role;
grant execute on function public.admin_learning_whatsapp_claim(),public.admin_learning_whatsapp_finish(uuid,integer,text) to service_role;
notify pgrst,'reload schema';
