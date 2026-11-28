begin;
set search_path=public,extensions;
select plan(19);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('sub',p,'aal','aal2','role','authenticated')::text,true);
$$;
create function pg_temp.program(p_code text) returns uuid language sql security definer set search_path='' as $$
  select id from public.programs where code=p_code;
$$;
create function pg_temp.application(p_code text) returns uuid language sql security definer set search_path='' as $$
  select a.id from private.learning_applications a join public.programs p on p.id=a.program_id
  where p.code=p_code and a.student_id='99000000-0000-0000-0000-000000000015';
$$;
create function pg_temp.submit(p_code text,p_pricing text,p_amount numeric default null,p_currency text default null) returns uuid language sql as $$
  select public.learning_submit_application(p_code,'99000000-0000-0000-0000-000000000015','parent@example.test','ar',p_pricing,p_amount,p_currency);
$$;

insert into public.centers(id,name,code,country_code,currency,timezone)
values ('99000000-0000-0000-0000-000000000001','Test Admissions','T99','EG','EGP','Africa/Cairo');
insert into public.profiles(id,full_name,username,account_kind,phone) values
  ('99000000-0000-0000-0000-000000000002','Admissions Admin','test.admission.admin','staff',null),
  ('99000000-0000-0000-0000-000000000003','Linked Child','test.admission.child','student',null),
  ('99000000-0000-0000-0000-000000000004','Linked Parent',null,'guardian','+2010009914'),
  ('99000000-0000-0000-0000-000000000005','Other Parent',null,'guardian','+2010009915');
insert into public.user_global_roles(user_id,role) values ('99000000-0000-0000-0000-000000000002','admin');
insert into public.students(id,profile_id,home_center_id)
values ('99000000-0000-0000-0000-000000000015','99000000-0000-0000-0000-000000000003','99000000-0000-0000-0000-000000000001');
insert into public.guardian_students(guardian_id,student_id,is_primary)
values ('99000000-0000-0000-0000-000000000004','99000000-0000-0000-0000-000000000015',true);
insert into public.center_programs(center_id,program_id)
select '99000000-0000-0000-0000-000000000001',id from public.programs where code in ('C01','C02');
insert into public.circles(id,center_id,name,type,program_id,capacity) values
  ('99000000-0000-0000-0000-000000000021','99000000-0000-0000-0000-000000000001','Test Free Class','course',pg_temp.program('C01'),1),
  ('99000000-0000-0000-0000-000000000022','99000000-0000-0000-0000-000000000001','Test Paid Class','course',pg_temp.program('C02'),1);

select pg_temp.login('99000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.learning_catalog_save(pg_temp.program('C01'),0,'publish',
  '{"description_ar":"Test free","outline_ar":"Learning","language":"ar","mode":"live","pricing":"free"}');
select public.learning_catalog_save(pg_temp.program('C02'),0,'publish',
  '{"description_ar":"Test paid","outline_ar":"Learning","language":"ar","mode":"live","pricing":"monthly","amount":"35","currency":"USD"}');
reset role;

select ok(not has_function_privilege('anon','public.learning_submit_application(text,uuid,text,text,text,numeric,text)','execute'),'anonymous users cannot apply');
select pg_temp.login('99000000-0000-0000-0000-000000000005');
set local role authenticated;
select throws_ok($$select pg_temp.submit('C01','free')$$,'42501','application_forbidden','unlinked guardian cannot apply');
select is(public.my_learning_applications(),'[]'::jsonb,'unlinked guardian sees no applications');
reset role;
select pg_temp.login('99000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(jsonb_array_length(public.learning_application_options()),1,'guardian can select their child');
select throws_ok($$select pg_temp.submit('C03','free')$$,'P0001','application_offer_unavailable','unpublished courses cannot accept applications');
select throws_ok($$select pg_temp.submit('C02','monthly',34,'USD')$$,'P0001','application_offer_changed','application must match displayed fee');
select lives_ok($$select pg_temp.submit('C02','monthly',35,'USD')$$,'guardian applies to a paid course');
select throws_ok($$select pg_temp.submit('C02','monthly',35,'USD')$$,'P0001','application_duplicate','same student cannot have duplicate open applications');
select throws_ok($$select public.learning_admin_applications()$$,'42501','application_forbidden','guardian has no reviewer access');
reset role;
select pg_temp.login('99000000-0000-0000-0000-000000000003');
set local role authenticated;
select lives_ok($$select pg_temp.submit('C01','free')$$,'student submits their own application');
select is(jsonb_array_length(public.my_learning_applications()),2,'student can see both of their applications');
reset role;

select pg_temp.login('99000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.learning_review_application(pg_temp.application('C02'),'activate',null,null,'paid')$$,
  'P0001','application_state_changed','activation requires approval');
select throws_ok($$select public.learning_review_application(pg_temp.application('C02'),'approve','99000000-0000-0000-0000-000000000021',null,null)$$,
  'P0001','application_group_unavailable','reviewer cannot pick a group from another course');
select public.learning_review_application(pg_temp.application('C02'),'approve','99000000-0000-0000-0000-000000000022',null,null);
select throws_ok($$select public.learning_review_application(pg_temp.application('C02'),'activate',null,null,null)$$,
  'P0001','application_payment_required','paid application requires verified payment reference');
select public.learning_review_application(pg_temp.application('C02'),'activate',null,null,'PAY-99');
select public.learning_review_application(pg_temp.application('C02'),'activate',null,null,'PAY-99');
select public.learning_review_application(pg_temp.application('C01'),'approve','99000000-0000-0000-0000-000000000021',null,null);
select public.learning_review_application(pg_temp.application('C01'),'activate',null,null,null);
select is(jsonb_array_length(public.learning_admin_applications('99000000-0000-0000-0000-000000000015','closed')),2,'both activations appear in administrative history');
reset role;
select is((select count(*) from private.learning_applications where status='active' and subscription_id is not null),2::bigint,'each approved application links to its subscription');
select is((select payment_reference from private.learning_subscription_periods where id=(select subscription_id from private.learning_applications where id=pg_temp.application('C02'))),
  'PAY-99','verified reference is recorded with the subscription');
select is((select count(*) from private.subscription_confirmation_emails where subscription_id in (select subscription_id from private.learning_applications)),2::bigint,'each application queues one confirmation email including retries');
select is((select count(*) from private.learning_whatsapp_jobs where kind='subscription' and scope_id in (select subscription_id from private.learning_applications)),2::bigint,'activation uses the existing WhatsApp confirmation queue');

select * from finish();
rollback;
