-- D196: حذف البيانات بين تاريخين لمدير النظام وحده (spec/83)
begin;
set search_path=public,extensions;
select plan(23);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('sub',p,'aal','aal2','role','authenticated')::text,true);
$$;

insert into public.centers(id,name,code,country_code,currency,timezone)
values ('96000000-0000-0000-0000-000000000001','Purge Center','T96','EG','EGP','Africa/Cairo');
insert into public.profiles(id,full_name,username,account_kind) values
  ('96000000-0000-0000-0000-000000000002','Purge Admin','test.purge.admin','staff'),
  ('96000000-0000-0000-0000-000000000003','Purge Director','test.purge.director','staff'),
  ('96000000-0000-0000-0000-000000000004','Purge Teacher','test.purge.teacher','staff'),
  ('96000000-0000-0000-0000-000000000005','Purge Student A','test.purge.sa','student'),
  ('96000000-0000-0000-0000-000000000006','Purge Student B','test.purge.sb','student');
insert into public.user_global_roles(user_id,role) values
  ('96000000-0000-0000-0000-000000000002','admin'),
  ('96000000-0000-0000-0000-000000000003','academy_director');
insert into public.students(id,profile_id,home_center_id) values
  ('96000000-0000-0000-0000-000000000015','96000000-0000-0000-0000-000000000005','96000000-0000-0000-0000-000000000001'),
  ('96000000-0000-0000-0000-000000000016','96000000-0000-0000-0000-000000000006','96000000-0000-0000-0000-000000000001');
insert into public.circles(id,center_id,name,type) values
  ('96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','Purge Circle','hifz');
insert into public.center_memberships(user_id,center_id,role) values ('96000000-0000-0000-0000-000000000004','96000000-0000-0000-0000-000000000001','teacher');
insert into public.circle_teachers(circle_id,user_id,kind) values
  ('96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000004','main');
-- A مسجَّل من يناير (شهر يناير عليه تقرير معتمد)، وB من فبراير
insert into public.enrollments(id,student_id,circle_id,start_date) values
  ('96000000-0000-0000-0000-000000000031','96000000-0000-0000-0000-000000000015','96000000-0000-0000-0000-000000000021','2026-01-05'),
  ('96000000-0000-0000-0000-000000000032','96000000-0000-0000-0000-000000000016','96000000-0000-0000-0000-000000000021','2026-02-03');
insert into public.student_attendance(student_id,circle_id,center_id,work_date,status,entered_by) values
  ('96000000-0000-0000-0000-000000000015','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','2026-01-10','present','96000000-0000-0000-0000-000000000004'),
  ('96000000-0000-0000-0000-000000000015','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','2026-02-10','present','96000000-0000-0000-0000-000000000004'),
  ('96000000-0000-0000-0000-000000000016','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','2026-02-10','absent','96000000-0000-0000-0000-000000000004'),
  ('96000000-0000-0000-0000-000000000016','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','2026-03-10','present','96000000-0000-0000-0000-000000000004');
insert into public.teacher_attendance(user_id,center_id,work_date,status) values
  ('96000000-0000-0000-0000-000000000004','96000000-0000-0000-0000-000000000001','2026-01-10','present'),
  ('96000000-0000-0000-0000-000000000004','96000000-0000-0000-0000-000000000001','2026-02-10','present');
-- عمل في فبراير يُحذف، وعمل في مارس «أنجزه» (fulfills_id) يبقى
insert into public.student_work(id,student_id,circle_id,center_id,teacher_id,entered_by,work_date,kind,quarters) values
  ('96000000-0000-0000-0000-000000000041','96000000-0000-0000-0000-000000000016','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000004','96000000-0000-0000-0000-000000000004','2026-02-11','new_assignment',2),
  ('96000000-0000-0000-0000-000000000043','96000000-0000-0000-0000-000000000015','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000004','96000000-0000-0000-0000-000000000004','2026-01-11','review',1);
insert into public.student_work(id,student_id,circle_id,center_id,teacher_id,entered_by,work_date,kind,quarters,fulfills_id) values
  ('96000000-0000-0000-0000-000000000042','96000000-0000-0000-0000-000000000016','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000004','96000000-0000-0000-0000-000000000004','2026-03-02','new_memorization',2,'96000000-0000-0000-0000-000000000041');
insert into public.monthly_reports(id,circle_id,center_id,teacher_id,period) values
  ('96000000-0000-0000-0000-000000000051','96000000-0000-0000-0000-000000000021','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000004','2026-01-01');
insert into public.monthly_report_rows(report_id,student_id) values
  ('96000000-0000-0000-0000-000000000051','96000000-0000-0000-0000-000000000015');
update public.monthly_reports set status='approved', approved_at=now() where id='96000000-0000-0000-0000-000000000051';

create temp table k as select array['student_attendance','teacher_attendance','student_work','enrollments'] as kinds;
grant select on k to authenticated;

-- ---------------------------------------------------------------- مدير النظام وحده
select ok(not has_function_privilege('anon','public.admin_purge_preview(text[],date,date,uuid,uuid)','execute'),'لا وصول للزائر');
select ok(not exists (select 1 from public.permissions where code like '%purge%'),'الصلاحية خارج الكتالوج فلا تظهر في شاشة الصلاحيات ولا تُمنح');
select pg_temp.login('96000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$select public.admin_purge_preview((select kinds from k),'2026-01-01','2026-02-28')$$,'P0001','forbidden','مدير الأكاديمية لا يحذف');
reset role;
select pg_temp.login('96000000-0000-0000-0000-000000000004');
set local role authenticated;
select throws_ok($$select public.admin_purge_rows((select kinds from k),'2026-01-01','2026-02-28')$$,'P0001','forbidden','المعلم لا يقرأ سجلات الحذف');
reset role;

-- ---------------------------------------------------------------- التحقق من المدخلات
select pg_temp.login('96000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.admin_purge_preview(array['journal_entries'],'2026-01-01','2026-02-28')$$,'P0001','validation_failed','المالية ليست بنداً');
select throws_ok($$select public.admin_purge_preview(array['student_attendance'],'2026-03-01','2026-02-01')$$,'P0001','validation_failed','البداية بعد النهاية');
select throws_ok($$select public.admin_purge_preview(array['student_attendance'],'2025-01-01','2026-02-28')$$,'P0001','validation_failed','المدة لا تتجاوز سنة');

-- ---------------------------------------------------------------- المعاينة
create temp table pv as select public.admin_purge_preview((select kinds from k),'2026-01-01','2026-02-28') as v;
select is((select (i->>'count')::int from pv, jsonb_array_elements(v->'items') i where i->>'kind'='student_attendance'),2,'حضور طلاب فبراير يُحذف');
select is((select (i->>'excluded')::int from pv, jsonb_array_elements(v->'items') i where i->>'kind'='student_attendance'),1,'حضور يناير المعتمد مستثنى');
select is((select i->'excluded_months' from pv, jsonb_array_elements(v->'items') i where i->>'kind'='student_attendance'),'["2026-01"]'::jsonb,'الشهر المستثنى معروض');
select is((select (i->>'count')::int from pv, jsonb_array_elements(v->'items') i where i->>'kind'='teacher_attendance'),1,'حضور المعلم في شهر تقريره المعتمد مستثنى');
select is((select (i->>'count')::int||'/'||(i->>'active') from pv, jsonb_array_elements(v->'items') i where i->>'kind'='enrollments'),'1/1','تسجيل B يُحذف وهو نشط، وA مستثنى');
select is((select jsonb_array_length(public.admin_purge_rows((select kinds from k),'2026-01-01','2026-02-28')->'student_work')),1,'نسخة Excel بسجلات الحذف نفسها');

-- ---------------------------------------------------------------- التنفيذ
select throws_ok($$select public.admin_purge_execute((select kinds from k),'2026-01-01','2026-02-28',null,null,(select v->>'token' from pv),'نعم','00000000-0000-0000-0000-000000000000.xlsx')$$,
  'P0001','validation_failed','عبارة التأكيد إلزامية');
select throws_ok($$select public.admin_purge_execute((select kinds from k),'2026-01-01','2026-02-28',null,null,(select v->>'token' from pv),'حذف نهائي',null)$$,
  'P0001','validation_failed','النسخة إلزامية');
reset role;
insert into public.teacher_attendance(user_id,center_id,work_date,status) values
  ('96000000-0000-0000-0000-000000000004','96000000-0000-0000-0000-000000000001','2026-02-12','present');
select pg_temp.login('96000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.admin_purge_execute((select kinds from k),'2026-01-01','2026-02-28',null,null,(select v->>'token' from pv),'حذف نهائي','00000000-0000-0000-0000-000000000000.xlsx')$$,
  'P0001','invalid_state','تغيّر البيانات بعد المعاينة يرفض التنفيذ');
update pv set v = public.admin_purge_preview((select kinds from k),'2026-01-01','2026-02-28');
create temp table res as select public.admin_purge_execute((select kinds from k),'2026-01-01','2026-02-28',null,null,(select v->>'token' from pv),'حذف نهائي','00000000-0000-0000-0000-000000000000.xlsx') as v;
reset role;
select is((select v->'deleted' from res),'{"enrollments": 1, "student_work": 1, "student_attendance": 2, "teacher_attendance": 2}'::jsonb,'الأعداد المحذوفة = المعاينة');
select is((select array_agg(work_date order by work_date) from public.student_attendance where circle_id='96000000-0000-0000-0000-000000000021'),
  array['2026-01-10','2026-03-10']::date[],'بقي يناير المعتمد وما بعد المدة');
select is((select fulfills_id from public.student_work where id='96000000-0000-0000-0000-000000000042'),null,'العمل الباقي فُكَّ ربطه بالمحذوف');
select ok(exists (select 1 from public.student_work where id='96000000-0000-0000-0000-000000000043'),'عمل الشهر المعتمد باقٍ');
select is((select array_agg(id::text order by id) from public.enrollments where circle_id='96000000-0000-0000-0000-000000000021'),
  array['96000000-0000-0000-0000-000000000031'],'تسجيل A (له تقرير معتمد) باقٍ');
select is((select count(*)::int from audit.audit_log where action='data_purge' and entity_id='00000000-0000-0000-0000-000000000000.xlsx'),1,'قيد تدقيق ملخص للعملية');
select throws_ok($$update public.student_work set fulfills_id='96000000-0000-0000-0000-000000000043' where id='96000000-0000-0000-0000-000000000042'$$,
  'P0001',null,'خارج الحذف لا يُفك fulfills_id') ;

select * from finish();
rollback;
