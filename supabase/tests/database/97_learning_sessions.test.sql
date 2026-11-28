begin;
set search_path=public,extensions;
select plan(49);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('sub',p,'aal','aal2','role','authenticated')::text,true);
$$;
create function pg_temp.slot(p_hours integer) returns uuid language sql security definer set search_path='' as $$
  select id from private.learning_slots where starts_at=(now()+make_interval(hours=>p_hours)) and cancelled_at is null;
$$;
create function pg_temp.book(p_hours integer,p_student uuid) returns void language sql as $$
  select public.learning_book(pg_temp.slot(p_hours),p_student);
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
('97000000-0000-0000-0000-000000000001','Learning Test','T97','EG','EGP','Africa/Cairo');
insert into public.profiles(id,full_name,username,account_kind,phone) values
('97000000-0000-0000-0000-000000000002','Learning Teacher','learning.teacher','staff','+2010000972'),
('97000000-0000-0000-0000-000000000003','Child One','learning.child1','student',null),
('97000000-0000-0000-0000-000000000004','Child Two','learning.child2','student',null),
('97000000-0000-0000-0000-000000000005','Learning Parent',null,'guardian','+2010000975'),
('97000000-0000-0000-0000-000000000006','Another Parent',null,'guardian','+2010000976');
insert into public.center_memberships(user_id,center_id,role) values
('97000000-0000-0000-0000-000000000002','97000000-0000-0000-0000-000000000001','teacher');
insert into public.circles(id,center_id,name,type,delivery_mode) values
('97000000-0000-0000-0000-000000000007','97000000-0000-0000-0000-000000000001','Learning Class','course','online');
insert into public.circle_teachers(circle_id,user_id,kind,valid_from) values
('97000000-0000-0000-0000-000000000007','97000000-0000-0000-0000-000000000002','main',current_date-1);
insert into public.students(id,profile_id,home_center_id) values
('97000000-0000-0000-0000-000000000013','97000000-0000-0000-0000-000000000003','97000000-0000-0000-0000-000000000001'),
('97000000-0000-0000-0000-000000000014','97000000-0000-0000-0000-000000000004','97000000-0000-0000-0000-000000000001');
insert into public.guardian_students(guardian_id,student_id,is_primary) values
('97000000-0000-0000-0000-000000000005','97000000-0000-0000-0000-000000000013',true),
('97000000-0000-0000-0000-000000000005','97000000-0000-0000-0000-000000000014',true);
insert into public.enrollments(student_id,circle_id,start_date)
select id,'97000000-0000-0000-0000-000000000007',current_date-1 from public.students where id::text like '97000000-%';
select private.record_learning_subscription(gen_random_uuid(),e.id,'Learning Class',(now() at time zone 'Africa/Cairo')::date,
  'free',null,'97000000-0000-0000-0000-000000000002','learning@example.test','ar')
from public.enrollments e where e.circle_id='97000000-0000-0000-0000-000000000007';
select is((select count(*) from private.learning_whatsapp_jobs where kind='subscription'),2::bigint,'each activation adds one WhatsApp job');
select is(public.admin_learning_whatsapp_claim(),null::jsonb,'activation without consent cannot send');
select is((select count(*) from private.learning_whatsapp_jobs where status='cancelled'),2::bigint,'no opt-in cancels both activations');

select pg_temp.login('97000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.learning_whatsapp_preference(true,'Africa/Cairo');
select is(public.learning_publish_slots('97000000-0000-0000-0000-000000000007',(now()+interval '2 hours') at time zone 'UTC',
  'UTC',60,2,1,null),1,'teacher publishes group availability');
select throws_ok($$select public.learning_manage_slot(pg_temp.slot(2),null,'teams_url','https://teams.microsoft.com/meet/sample')$$,
  'P0001','learning_invalid','manual meeting URLs are rejected');
select throws_ok($$select public.learning_meeting_settings()$$,'42501','learning_forbidden','teacher cannot access host settings');
select throws_ok($$select public.learning_set_meeting_provider('zoom')$$,'42501','learning_forbidden','teacher cannot change provider');
select is(public.learning_publish_slots('97000000-0000-0000-0000-000000000007',(now()+interval '4 hours') at time zone 'UTC',
  'UTC',120,1,1,null),1,'teacher publishes 120-minute individual availability');
select throws_ok($$select public.learning_publish_slots('97000000-0000-0000-0000-000000000007',
  (now()+interval '2 hours') at time zone 'UTC','UTC',60,1,1,null)$$,'P0001','learning_conflict','duplicate teacher time rejected');
reset role;

select pg_temp.login('97000000-0000-0000-0000-000000000006');
set local role authenticated;
select throws_ok($$select pg_temp.book(2,'97000000-0000-0000-0000-000000000013')$$,'42501','learning_forbidden','unlinked parent cannot book');
select is(public.learning_schedule()->'learning','[]'::jsonb,'unlinked parent sees no slots or booking data');
reset role;
select pg_temp.login('97000000-0000-0000-0000-000000000005');
set local role authenticated;
select public.learning_whatsapp_preference(true,'Europe/Paris');
select throws_ok($$select pg_temp.book(4,'97000000-0000-0000-0000-000000000013')$$,
  'P0001','learning_provider_unavailable','an unlinked teacher cannot receive bookings');
reset role;
insert into private.learning_meeting_hosts(provider,teacher_id,host_email)
values ('google_meet','97000000-0000-0000-0000-000000000002','teacher@example.test');
select is((select meeting_provider from private.learning_slots where id=pg_temp.slot(2)),'google_meet','new slots default to Google Meet');
set local role authenticated;
select lives_ok($$select pg_temp.book(4,'97000000-0000-0000-0000-000000000013')$$,'first child takes last individual seat');
select throws_ok($$select pg_temp.book(4,'97000000-0000-0000-0000-000000000014')$$,'P0001','learning_unavailable','last seat cannot be double-booked');
select lives_ok($$select pg_temp.book(2,'97000000-0000-0000-0000-000000000013')$$,'first group booking');
select lives_ok($$select pg_temp.book(2,'97000000-0000-0000-0000-000000000014')$$,'second group booking');
select is(public.learning_schedule()->'learning'->0->>'url',null::text,'meeting URL hidden outside join window');
reset role;
select is((select count(*) from private.learning_whatsapp_jobs where scope_id=pg_temp.slot(2) and kind='teacher_hour'),1::bigint,'group has one teacher reminder');
select is((select min(due_at) from private.learning_whatsapp_jobs where scope_id=pg_temp.slot(2)),now()+interval '1 hour','reminders due one hour before class');
create temporary table room_job as select public.admin_learning_meeting_claim('google_meet') as job;
select is((select job->>'id' from room_job),pg_temp.slot(2)::text,'two bookings in a group yield one room');
select public.admin_learning_meeting_finish(pg_temp.slot(2),(select (job->>'attempt')::uuid from room_job),
  'ready','https://meet.google.com/abc-defg-hij','spaces/mock');
select is(public.admin_learning_meeting_claim('google_meet')->>'id',pg_temp.slot(4)::text,'next claim is the booked two-hour slot');
select is(public.admin_learning_meeting_claim('google_meet'),null::jsonb,'the same slot cannot be claimed twice');

select pg_temp.login('97000000-0000-0000-0000-000000000002');
set local role authenticated;
select ok(public.learning_manual_reminder(pg_temp.slot(2),'97000000-0000-0000-0000-000000000013'),'teacher can send one valid manual reminder');
select ok(not public.learning_manual_reminder(pg_temp.slot(2),'97000000-0000-0000-0000-000000000013'),'manual reminder cannot be sent twice');
reset role;
create temporary table test_job as select public.admin_learning_whatsapp_claim() as job;
select is((select job->>'timezone' from test_job),'Europe/Paris','reminder uses opted-in recipient timezone');
select public.admin_learning_whatsapp_finish((select (job->>'id')::uuid from test_job),1,'accepted');
select pg_temp.login('97000000-0000-0000-0000-000000000005');
set local role authenticated;
select public.learning_whatsapp_preference(false,null);
reset role;
update private.learning_whatsapp_jobs set due_at=now() where kind='student_hour';
select is(public.admin_learning_whatsapp_claim(),null::jsonb,'withdrawn consent suppresses due student reminders');

insert into public.user_global_roles(user_id,role) values ('97000000-0000-0000-0000-000000000002','admin');
select pg_temp.login('97000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.learning_set_meeting_provider('zoom');
select is(public.learning_meeting_settings()->>'provider','zoom','administrator can choose Zoom');
select public.learning_publish_slots('97000000-0000-0000-0000-000000000007',(now()+interval '8 hours') at time zone 'UTC',
  'UTC',120,1,1,null);
reset role;
select is((select meeting_provider from private.learning_slots where id=pg_temp.slot(8)),'zoom','new slot uses the selected provider');
select is((select meeting_provider from private.learning_slots where id=pg_temp.slot(2)),'google_meet','confirmed Meet slot retains its original provider');

select pg_temp.login('97000000-0000-0000-0000-000000000006');
set local role authenticated;
select throws_ok($$select public.learning_reschedule_slot(pg_temp.slot(8),(now()+interval '9 hours') at time zone 'UTC',
  'UTC',90,now()+interval '8 hours',now()+interval '10 hours')$$,'42501','learning_forbidden','unrelated user cannot edit a time');
reset role;

select pg_temp.login('97000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.learning_reschedule_slot(pg_temp.slot(8),(now()+interval '2 hours') at time zone 'UTC',
  'UTC',90,now()+interval '8 hours',now()+interval '10 hours')$$,'P0001','learning_conflict','editor rejects overlapping teacher times');
select is(public.learning_admin_publish_slots('97000000-0000-0000-0000-000000000007','97000000-0000-0000-0000-000000000002',
  (now()+interval '12 hours') at time zone 'UTC','UTC',60,10,1),1,'administrator can enter confirmed teacher time');
select throws_ok($$select public.learning_reschedule_slot(pg_temp.slot(2),(now()+interval '10 hours') at time zone 'UTC',
  'UTC',60,now()+interval '2 hours',now()+interval '3 hours')$$,'P0001','learning_reschedule_linked','a provisioned room is not silently moved');
reset role;

create temporary table moved_slot as select pg_temp.slot(4) id;
grant select on moved_slot to authenticated;
update private.learning_slots set meeting_state='pending' where id=(select id from moved_slot);
set local role authenticated;
select lives_ok($$select public.learning_reschedule_slot((select id from moved_slot),(now()+interval '5 hours') at time zone 'UTC',
  'UTC',105,now()+interval '4 hours',now()+interval '6 hours')$$,'booked slot can be moved before external handoff');
select throws_ok($$select public.learning_reschedule_slot((select id from moved_slot),(now()+interval '7 hours') at time zone 'UTC',
  'UTC',90,now()+interval '4 hours',now()+interval '6 hours')$$,'P0001','learning_schedule_changed','stale editor cannot overwrite a move');
reset role;
select is((select count(*) from private.learning_bookings where slot_id=(select id from moved_slot) and cancelled_at is null),1::bigint,'reschedule keeps existing booking');
select is((select due_at from private.learning_whatsapp_jobs where scope_id=(select id from moved_slot) and kind='student_hour'),
  now()+interval '4 hours','reschedule moves the reminder to one hour before the new start');

insert into private.learning_deferred_link_circles(circle_id) values ('97000000-0000-0000-0000-000000000007');
select pg_temp.login('97000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(public.learning_slot_booking_policy(pg_temp.slot(8),'97000000-0000-0000-0000-000000000013')->>'before_link',
  'true','booking policy exposes the permission before the host is linked');
select lives_ok($$select pg_temp.book(8,'97000000-0000-0000-0000-000000000013')$$,'parent books with no Zoom host');
select ok(exists(select 1 from jsonb_array_elements(public.learning_schedule()->'learning') s
  where s->>'id'=pg_temp.slot(8)::text and (s->>'booked')::boolean and (s->>'before_link')::boolean
    and s->>'url' is null),'schedule confirms the booking while waiting for the link');
reset role;
select is(public.admin_learning_meeting_claim('zoom'),null::jsonb,'room creation waits for a host');
update private.learning_whatsapp_jobs set due_at=now() where scope_id=pg_temp.slot(8) and kind='teacher_hour';
select is(public.admin_learning_whatsapp_claim(),null::jsonb,'an unlinked reserved lesson does not send a reminder');
select is((select status from private.learning_whatsapp_jobs where scope_id=pg_temp.slot(8) and kind='teacher_hour'),
  'pending','the reminder stays queued while the link is missing');
select pg_temp.login('97000000-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok($$select public.learning_reschedule_slot(pg_temp.slot(8),(now()+interval '9 hours') at time zone 'UTC',
  'UTC',90,now()+interval '8 hours',now()+interval '10 hours')$$,'admin can move a booking waiting for its link');
select public.learning_set_meeting_provider('google_meet');
reset role;
create temporary table deferred_room_job as select public.admin_learning_meeting_claim('google_meet') as job;
select is((select job->>'id' from deferred_room_job),pg_temp.slot(9)::text,'selected linked provider picks up the rescheduled booking');
select public.admin_learning_meeting_finish(pg_temp.slot(9),(select (job->>'attempt')::uuid from deferred_room_job),
  'ready','https://meet.google.com/abc-defg-hij','spaces/deferred');
select is((select s.meeting_provider||':'||s.meeting_state from private.learning_slots s where s.id=pg_temp.slot(9)),
  'google_meet:ready','the link is saved on the same reserved slot');
select is(public.admin_learning_meeting_claim('google_meet'),null::jsonb,'the reserved slot does not get a second meeting');
update private.learning_slots set starts_at=now()+interval '10 minutes',ends_at=now()+interval '70 minutes' where id=pg_temp.slot(9);
select pg_temp.login('97000000-0000-0000-0000-000000000005');
set local role authenticated;
select ok(exists(select 1 from jsonb_array_elements(public.learning_schedule()->'learning') s
  where (s->>'booked')::boolean and s->>'url'='https://meet.google.com/abc-defg-hij'),
  'the existing booking exposes the link within the join window');
reset role;

select * from finish();
rollback;
