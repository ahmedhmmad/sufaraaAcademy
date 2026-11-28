begin;
set search_path = public, extensions;
select plan(11);

select private.queue_subscription_confirmation('a5000000-0000-0000-0000-000000000001',
  '2026-11-28T12:00Z', 'student@example.test', 'Reading', '2026-11-28T12:00Z', '/learn/my-courses', 'en');
select private.queue_subscription_confirmation('a5000000-0000-0000-0000-000000000001',
  '2026-11-28T12:00Z', 'other@example.test', 'Reading', '2026-11-28T12:00Z', '/learn/my-courses', 'en');
select is((select count(*) from private.subscription_confirmation_emails), 1::bigint, 'activation replay preserves one message');

create temporary table claimed as select public.admin_claim_subscription_confirmation() as job;
select is((select job->>'email' from claimed), 'student@example.test', 'claim retains the original recipient');
select is(public.admin_claim_subscription_confirmation(), null::jsonb, 'in-flight mail cannot be claimed twice');
select ok(public.admin_finish_subscription_confirmation(
  (select (job->>'attempt_id')::uuid from claimed), 'deferred', null, 429), 'provider limit defers the message');
select is(public.admin_claim_subscription_confirmation(), null::jsonb, 'deferred mail waits for backoff');

update private.subscription_confirmation_emails set available_at = clock_timestamp();
update claimed set job = public.admin_claim_subscription_confirmation();
select ok(public.admin_finish_subscription_confirmation(
  (select (job->>'attempt_id')::uuid from claimed), 'accepted', 'provider-id', null), 'provider receipt finalizes retry');
select is((select status || ':' || provider_id from private.subscription_confirmation_emails),
  'accepted:provider-id', 'accepted message retains receipt');

select private.queue_subscription_confirmation('a5000000-0000-0000-0000-000000000002',
  '2026-11-28T12:00Z', 'student@example.test', 'Reading', '2026-11-28T12:00Z', '/learn/my-courses', 'en');
update claimed set job = public.admin_claim_subscription_confirmation();
update private.subscription_confirmation_attempts set started_at = clock_timestamp() - interval '3 minutes' where finished_at is null;
select is(public.admin_claim_subscription_confirmation(), null::jsonb, 'an interrupted send is not retried automatically');
select is((select status from private.subscription_confirmation_emails where subscription_id = 'a5000000-0000-0000-0000-000000000002'),
  'unknown', 'interrupted send requires reconciliation');

insert into private.subscription_confirmation_attempts (email_id, finished_at)
select (select id from private.subscription_confirmation_emails where status = 'accepted'), clock_timestamp()
from generate_series(1, 47);
select private.queue_subscription_confirmation('a5000000-0000-0000-0000-000000000003',
  '2026-11-28T12:00Z', 'student@example.test', 'Reading', '2026-11-28T12:00Z', '/learn/my-courses', 'en');
select is(public.admin_claim_subscription_confirmation(), null::jsonb, 'the free plan hourly quota leaves excess mail queued');

select ok(not has_function_privilege('authenticated', 'public.admin_claim_subscription_confirmation()', 'execute')
  and not has_function_privilege('anon', 'public.admin_finish_subscription_confirmation(uuid,text,text,integer)', 'execute')
  and not has_table_privilege('service_role', 'private.subscription_confirmation_emails', 'select'), 'worker cannot expose queue contents to clients');

select * from finish();
rollback;
