-- D188: keep enrolment activation and delivery independent. The activation transaction calls
-- private.queue_subscription_confirmation once per confirmed subscription period.
create table private.subscription_confirmation_emails (
  id uuid primary key default gen_random_uuid(),
  subscription_id uuid not null,
  period_start timestamptz not null check (isfinite(period_start)),
  email text not null check (length(email) <= 320 and email ~ '^[^[:space:]@]+@[^[:space:]@]+$'),
  course_name text not null check (length(btrim(course_name)) between 1 and 240),
  activated_at timestamptz not null check (isfinite(activated_at)),
  learning_path text not null check (learning_path ~ '^/[^/]' and length(learning_path) <= 500),
  language text not null check (language in ('ar', 'en')),
  status text not null default 'pending' check (status in ('pending', 'sending', 'accepted', 'rejected', 'unknown')),
  available_at timestamptz not null default now(),
  provider_id text,
  http_status integer,
  unique (subscription_id, period_start),
  check ((status = 'accepted') = (provider_id is not null))
);
create index subscription_confirmation_pending on private.subscription_confirmation_emails (available_at, id)
  where status = 'pending';

create table private.subscription_confirmation_attempts (
  id uuid primary key default gen_random_uuid(),
  email_id uuid not null references private.subscription_confirmation_emails (id) on delete cascade,
  started_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz
);
create index subscription_confirmation_attempt_time on private.subscription_confirmation_attempts (started_at);
create unique index subscription_confirmation_one_attempt on private.subscription_confirmation_attempts (email_id)
  where finished_at is null;

create function private.queue_subscription_confirmation(
  p_subscription uuid, p_period_start timestamptz, p_email text, p_course text,
  p_activated_at timestamptz, p_learning_path text, p_language text
) returns void language sql set search_path = '' as $$
  insert into private.subscription_confirmation_emails
    (subscription_id, period_start, email, course_name, activated_at, learning_path, language)
  values (p_subscription, p_period_start, btrim(p_email), p_course, p_activated_at, p_learning_path, p_language)
  on conflict (subscription_id, period_start) do nothing;
$$;

create function public.admin_claim_subscription_confirmation() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now timestamptz;
  v_email private.subscription_confirmation_emails%rowtype;
  v_attempt uuid;
begin
  -- Serialize quota reservations across concurrent workers.
  perform pg_advisory_xact_lock(188, 1);
  v_now := clock_timestamp();

  -- A worker may have submitted a message before dying. These attempts need reconciliation.
  with expired as (
    update private.subscription_confirmation_attempts
       set finished_at = v_now
     where finished_at is null and started_at < v_now - interval '2 minutes'
     returning email_id
  )
  update private.subscription_confirmation_emails e set status = 'unknown'
  from expired where e.id = expired.email_id and e.status = 'sending';

  if (select count(*) from private.subscription_confirmation_attempts
      where started_at > v_now - interval '1 hour') >= 50
    or (select count(*) from private.subscription_confirmation_attempts
        where started_at > v_now - interval '31 days') >= 12000 then
    return null;
  end if;

  select * into v_email from private.subscription_confirmation_emails
  where status = 'pending' and available_at <= v_now
  order by available_at, id limit 1 for update skip locked;
  if not found then return null; end if;

  update private.subscription_confirmation_emails set status = 'sending' where id = v_email.id;
  insert into private.subscription_confirmation_attempts (email_id, started_at)
  values (v_email.id, v_now) returning id into v_attempt;
  return jsonb_build_object('attempt_id', v_attempt, 'email', v_email.email, 'course_name', v_email.course_name,
    'activated_at', v_email.activated_at, 'learning_path', v_email.learning_path, 'language', v_email.language);
end;
$$;

create function public.admin_finish_subscription_confirmation(
  p_attempt uuid, p_status text, p_provider_id text, p_http_status integer
) returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_email uuid;
begin
  if p_status is null or p_status not in ('accepted', 'rejected', 'unknown', 'deferred')
    or ((p_status = 'accepted') <> (nullif(btrim(p_provider_id), '') is not null)) then
    raise exception using message = 'invalid_subscription_confirmation_result';
  end if;

  -- Use the same lock order as claiming, so expiration and completion cannot disagree.
  perform pg_advisory_xact_lock(188, 1);
  update private.subscription_confirmation_attempts set finished_at = clock_timestamp()
  where id = p_attempt and finished_at is null returning email_id into v_email;
  if not found then return false; end if;

  update private.subscription_confirmation_emails
  set status = case when p_status = 'deferred' then 'pending' else p_status end,
      available_at = case when p_status = 'deferred'
        then clock_timestamp() + interval '1 hour' else available_at end,
      provider_id = nullif(btrim(p_provider_id), ''), http_status = p_http_status
  where id = v_email;
  return true;
end;
$$;

revoke all on private.subscription_confirmation_emails, private.subscription_confirmation_attempts
  from public, anon, authenticated, service_role;
revoke execute on function private.queue_subscription_confirmation(uuid, timestamptz, text, text, timestamptz, text, text)
  from public, anon, authenticated, service_role;
revoke execute on function public.admin_claim_subscription_confirmation() from public, anon, authenticated;
revoke execute on function public.admin_finish_subscription_confirmation(uuid, text, text, integer) from public, anon, authenticated;
grant execute on function public.admin_claim_subscription_confirmation() to service_role;
grant execute on function public.admin_finish_subscription_confirmation(uuid, text, text, integer) to service_role;
