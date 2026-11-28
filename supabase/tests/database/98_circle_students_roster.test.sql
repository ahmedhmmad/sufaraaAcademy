begin;
set search_path=public,extensions;
select plan(5);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('sub',p,'aal','aal2','role','authenticated')::text,true);
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
('98000000-0000-0000-0000-000000000001','Roster Test','T98','EG','EGP','Africa/Cairo');
insert into public.profiles(id,full_name,username,account_kind,phone) values
('98000000-0000-0000-0000-000000000002','Roster Teacher','roster.teacher','staff','+2010000982'),
('98000000-0000-0000-0000-000000000003','Roster Student','roster.student','student',null),
('98000000-0000-0000-0000-000000000004','Other Teacher','roster.other','staff','+2010000984');
insert into public.center_memberships(user_id,center_id,role) values
('98000000-0000-0000-0000-000000000002','98000000-0000-0000-0000-000000000001','teacher'),
('98000000-0000-0000-0000-000000000004','98000000-0000-0000-0000-000000000001','teacher');
insert into public.circles(id,center_id,name,type) values
('98000000-0000-0000-0000-000000000005','98000000-0000-0000-0000-000000000001','Roster Circle','hifz'),
('98000000-0000-0000-0000-000000000009','98000000-0000-0000-0000-000000000001','Other Circle','hifz');
insert into public.circle_teachers(circle_id,user_id,kind,valid_from) values
('98000000-0000-0000-0000-000000000005','98000000-0000-0000-0000-000000000002','main',current_date-1),
('98000000-0000-0000-0000-000000000009','98000000-0000-0000-0000-000000000004','main',current_date-1);
insert into public.students(id,profile_id,home_center_id) values
('98000000-0000-0000-0000-000000000006','98000000-0000-0000-0000-000000000003','98000000-0000-0000-0000-000000000001');
insert into public.enrollments(student_id,circle_id,start_date,status) values
('98000000-0000-0000-0000-000000000006','98000000-0000-0000-0000-000000000005',current_date-30,'active');
insert into public.student_details(student_id,guardian_phone,memorized_juz,other_courses) values
('98000000-0000-0000-0000-000000000006','+201039162430',5,true);

select pg_temp.login('98000000-0000-0000-0000-000000000002');
select is(jsonb_array_length(public.circle_students_roster('98000000-0000-0000-0000-000000000005')),1,'معلم الحلقة يرى طلابها');
select is(public.circle_students_roster('98000000-0000-0000-0000-000000000005') -> 0 ->> 'guardian_phone','+201039162430','ولي الأمر في الكشف');
select is((public.circle_students_roster('98000000-0000-0000-0000-000000000005') -> 0 ->> 'other_courses')::boolean,true,'الدورات الأخرى');
select pg_temp.login('98000000-0000-0000-0000-000000000004');
select throws_ok($$select public.circle_students_roster('98000000-0000-0000-0000-000000000005')$$,null,null,'معلم حلقة أخرى لا يراها');
reset role;
select throws_ok($$select * from public.admin_fetch_circle_national_ids('98000000-0000-0000-0000-000000000004','98000000-0000-0000-0000-000000000005')$$,null,null,'القراءة الجماعية بفاعل لا يقرأ الحلقة مرفوضة');
select * from finish();
rollback;
