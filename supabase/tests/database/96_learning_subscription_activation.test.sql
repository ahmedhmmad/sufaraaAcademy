begin;
set search_path = public, extensions;
select plan(15);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true);
$$;
create function pg_temp.activate(p_email text default 'student@example.test', p_day_offset int default 0, p_reference text default 'TEST-1')
returns uuid language sql as $$
  select public.activate_learning_subscription('96100000-0000-0000-0000-000000000001',
    '96100000-0000-0000-0000-000000000003', (now() at time zone 'Africa/Cairo')::date + p_day_offset,
    'verified_payment', p_reference, p_email, 'ar');
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('96000000-0000-0000-0000-00000000000a', 'Test Learning A', 'TLA', 'EG', 'EGP', 'Africa/Cairo'),
  ('96000000-0000-0000-0000-00000000000b', 'Test Learning B', 'TLB', 'EG', 'EGP', 'Africa/Cairo');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('96200000-0000-0000-0000-000000000001', 'Learning Operator', 'test.learn.operator', 'staff', null),
  ('96200000-0000-0000-0000-000000000002', 'Other Operator', 'test.learn.other', 'staff', null),
  ('96200000-0000-0000-0000-000000000011', 'Learning Student', 'test.learn.student', 'student', null),
  ('96200000-0000-0000-0000-000000000012', 'Other Student', 'test.learn.student2', 'student', null),
  ('96200000-0000-0000-0000-000000000021', 'Learning Guardian', null, 'guardian', '+2010009642');
insert into public.user_global_roles (user_id, role) values ('96200000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('96200000-0000-0000-0000-000000000002', '96000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('96100000-0000-0000-0000-000000000001','96200000-0000-0000-0000-000000000011','96000000-0000-0000-0000-00000000000a',current_date-30),
  ('96100000-0000-0000-0000-000000000002','96200000-0000-0000-0000-000000000012','96000000-0000-0000-0000-00000000000b',current_date-30);
insert into public.guardian_students (guardian_id, student_id) values
  ('96200000-0000-0000-0000-000000000021', '96100000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type) values
  ('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-00000000000a','Arabic circle','course');
insert into public.courses (circle_id, title) values ('96000000-0000-0000-0000-000000000001', 'Arabic course');
insert into public.enrollments (id, student_id, circle_id, start_date) values
  ('96100000-0000-0000-0000-000000000003','96100000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000001',current_date-30);

select is((select count(*) from private.subscription_confirmation_emails), 0::bigint, 'ordinary enrolment sends no email');
select pg_temp.login('96200000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select pg_temp.activate()$$, '42501', 'subscription_forbidden', 'other center cannot activate');
select is(public.student_learning_subscription_admin('96100000-0000-0000-0000-000000000001'), '[]'::jsonb, 'other center cannot view data');
reset role;

select pg_temp.login('96200000-0000-0000-0000-000000000001');
set local role authenticated;
select throws_ok($$select pg_temp.activate(p_reference := null)$$, 'P0001', 'subscription_invalid_details', 'verified payment requires a reference');
select throws_ok($$select pg_temp.activate(p_day_offset := 1)$$, 'P0001', 'subscription_invalid_details', 'future period cannot activate immediately');
select lives_ok($$select pg_temp.activate()$$, 'authorized operator activates the current period');
select is(pg_temp.activate(), pg_temp.activate(), 'activation replay returns original subscription');
select throws_ok($$select pg_temp.activate('changed@example.test')$$, 'P0001', 'subscription_period_conflict', 'replay cannot switch recipients');
select throws_ok($$select pg_temp.activate(p_day_offset := -1)$$, 'P0001', 'subscription_period_conflict', 'overlapping period cannot activate');
select is(public.student_learning_subscription_admin('96100000-0000-0000-0000-000000000001')->0->'periods'->0->>'email_status',
  'pending', 'operator sees queued message status');
reset role;
select is((select count(*) from private.subscription_confirmation_emails), 1::bigint, 'one email for one confirmed period');
select is((select course_name from private.subscription_confirmation_emails), 'Arabic course', 'message uses the actual course title');

select pg_temp.login('96200000-0000-0000-0000-000000000011');
set local role authenticated;
select is(public.my_learning_subscriptions()->0->>'active', 'true', 'learner sees active period');
reset role;
select pg_temp.login('96200000-0000-0000-0000-000000000021');
set local role authenticated;
select is(public.my_learning_subscriptions()->0->>'student', 'Learning Student', 'linked guardian sees the subscription');
reset role;
select pg_temp.login('96200000-0000-0000-0000-000000000012');
set local role authenticated;
select is(public.my_learning_subscriptions(), '[]'::jsonb, 'unrelated learner cannot see subscription');

select * from finish();
rollback;
