create table private.learning_subscription_periods (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid references public.enrollments(id) on delete cascade,
  course_name text not null check (length(btrim(course_name)) between 1 and 240),
  period_start date not null check (isfinite(period_start)),
  period_end date not null check (period_end > period_start and isfinite(period_end)),
  payment_kind text not null check (payment_kind in ('free', 'verified_payment', 'test')),
  payment_reference text check (length(btrim(payment_reference)) between 1 and 120),
  activated_at timestamptz not null default now(),
  activated_by uuid,
  unique (enrollment_id, period_start),
  check ((payment_kind = 'test') = (enrollment_id is null)),
  check ((payment_kind = 'test') = (activated_by is null)),
  check ((payment_kind = 'verified_payment') = (payment_reference is not null))
);
alter table private.learning_subscription_periods enable row level security;
revoke all on private.learning_subscription_periods from public, anon, authenticated, service_role;

-- The shared write is owner-only. A deployment smoke test can use a deterministic ID
-- with no enrolment, actor or entitlement.
create function private.record_learning_subscription(
  p_id uuid, p_enrollment uuid, p_course text, p_start date, p_kind text, p_reference text,
  p_actor uuid, p_email text, p_language text
) returns uuid language plpgsql set search_path = '' as $$
declare
  v_id uuid;
  v_at timestamptz;
begin
  insert into private.learning_subscription_periods
    (id, enrollment_id, course_name, period_start, period_end, payment_kind, payment_reference, activated_by)
  values (p_id, p_enrollment, p_course, p_start, (p_start + interval '1 month')::date, p_kind, p_reference, p_actor)
  on conflict do nothing
  returning id, activated_at into v_id, v_at;

  if v_id is null then
    select s.id into v_id
    from private.learning_subscription_periods s
    join private.subscription_confirmation_emails m on m.subscription_id = s.id
    where (s.id = p_id or (s.enrollment_id = p_enrollment and s.period_start = p_start))
      and s.payment_kind = p_kind and s.payment_reference is not distinct from p_reference
      and m.email = btrim(p_email) and m.language = p_language;
    if v_id is null then raise exception using message = 'subscription_period_conflict'; end if;
    return v_id;
  end if;

  perform private.queue_subscription_confirmation(v_id, p_start::timestamp at time zone 'Africa/Cairo',
    p_email, p_course, v_at, '/learn/my-courses', p_language);
  return v_id;
end;
$$;
revoke all on function private.record_learning_subscription(uuid,uuid,text,date,text,text,uuid,text,text)
  from public, anon, authenticated, service_role;

create function private.activate_learning_subscription(
  p_student uuid, p_enrollment uuid, p_start date, p_kind text, p_reference text, p_email text, p_language text
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := (select auth.uid());
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_enrollment public.enrollments;
  v_course text;
  v_reference text := nullif(btrim(p_reference), '');
begin
  select e.* into v_enrollment from public.enrollments e
  where e.id = p_enrollment and e.student_id = p_student for update;
  if not found or v_actor is null or not private.current_user_active()
    or not coalesce(private.has_permission('enrollments.manage', v_enrollment.center_id), false) then
    raise exception using errcode = '42501', message = 'subscription_forbidden';
  end if;

  if p_start is null or not isfinite(p_start) or p_start < v_enrollment.start_date or p_start > v_today
    or (p_start + interval '1 month')::date <= v_today or p_kind is null or p_kind not in ('free', 'verified_payment')
    or (p_kind = 'verified_payment') <> (v_reference is not null) or length(v_reference) > 120
    or p_email is null or length(btrim(p_email)) > 254 or btrim(p_email) !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    or p_language is null or p_language not in ('ar', 'en') then
    raise exception using message = 'subscription_invalid_details';
  end if;

  select coalesce(co.title, c.name) into v_course
  from public.circles c
  join public.students s on s.id = p_student and s.status = 'active'
  left join public.courses co on co.circle_id = c.id
  where c.id = v_enrollment.circle_id and c.active;
  if v_course is null or v_enrollment.status <> 'active' then
    raise exception using message = 'subscription_enrollment_inactive';
  end if;

  if exists (select 1 from private.learning_subscription_periods s
    where s.enrollment_id = p_enrollment and s.period_start <> p_start
      and s.period_start < (p_start + interval '1 month')::date and p_start < s.period_end) then
    raise exception using message = 'subscription_period_conflict';
  end if;

  return private.record_learning_subscription(gen_random_uuid(), p_enrollment, v_course,
    p_start, p_kind, v_reference, v_actor, p_email, p_language);
end;
$$;

create function private.student_learning_subscription_admin(p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', e.id, 'course', coalesce(co.title, c.name), 'start_date', e.start_date,
    'can_activate', e.status = 'active' and c.active and st.status = 'active',
    'periods', coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'start', s.period_start, 'end', s.period_end, 'email_status', m.status
    ) order by s.period_start desc)
    from private.learning_subscription_periods s
    join private.subscription_confirmation_emails m on m.subscription_id = s.id
    where s.enrollment_id = e.id), '[]'::jsonb)
  ) order by coalesce(co.title, c.name), e.id), '[]'::jsonb)
  from public.enrollments e
  join public.students st on st.id = e.student_id
  join public.circles c on c.id = e.circle_id
  left join public.courses co on co.circle_id = c.id
  where e.student_id = p_student and private.current_user_active()
    and private.has_permission('enrollments.manage', e.center_id)
    and (e.status = 'active' or exists
      (select 1 from private.learning_subscription_periods s where s.enrollment_id = e.id));
$$;

create function private.my_learning_subscriptions() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'course', s.course_name, 'student', p.full_name,
    'start', s.period_start, 'end', s.period_end,
    'active', e.status = 'active' and st.status = 'active' and c.active
      and (now() at time zone 'Africa/Cairo')::date >= s.period_start
      and (now() at time zone 'Africa/Cairo')::date < s.period_end
  ) order by s.period_start desc, s.id), '[]'::jsonb)
  from private.learning_subscription_periods s
  join public.enrollments e on e.id = s.enrollment_id
  join public.circles c on c.id = e.circle_id
  join public.students st on st.id = e.student_id
  join public.profiles p on p.id = st.profile_id
  where private.current_user_active() and (st.profile_id = (select auth.uid()) or exists
    (select 1 from public.guardian_students g where g.student_id = st.id and g.guardian_id = (select auth.uid())));
$$;

create function public.activate_learning_subscription(
  p_student uuid, p_enrollment uuid, p_start date, p_kind text, p_reference text, p_email text, p_language text
) returns uuid language sql security invoker set search_path = '' as $$
  select private.activate_learning_subscription(p_student, p_enrollment, p_start, p_kind, p_reference, p_email, p_language);
$$;
create function public.student_learning_subscription_admin(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select private.student_learning_subscription_admin(p_student);
$$;
create function public.my_learning_subscriptions() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select private.my_learning_subscriptions();
$$;

revoke all on function
  private.activate_learning_subscription(uuid,uuid,date,text,text,text,text),
  private.student_learning_subscription_admin(uuid), private.my_learning_subscriptions(),
  public.activate_learning_subscription(uuid,uuid,date,text,text,text,text),
  public.student_learning_subscription_admin(uuid), public.my_learning_subscriptions()
  from public, anon, authenticated, service_role;
grant execute on function
  private.activate_learning_subscription(uuid,uuid,date,text,text,text,text),
  private.student_learning_subscription_admin(uuid), private.my_learning_subscriptions(),
  public.activate_learning_subscription(uuid,uuid,date,text,text,text,text),
  public.student_learning_subscription_admin(uuid), public.my_learning_subscriptions()
  to authenticated;

notify pgrst, 'reload schema';
