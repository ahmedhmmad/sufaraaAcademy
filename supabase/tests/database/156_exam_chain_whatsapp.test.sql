-- spec/121 (D283): إشعار وواتساب في كل خطوة من الرصد إلى صدور الشهادات
begin;
select plan(26);

create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-0000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p text) returns text language plpgsql as $$
declare d text; m text; begin execute p; return 'ok';
exception when others then get stacked diagnostics d = pg_exception_detail, m = message_text; return m || '|' || coalesce(d::jsonb ->> 'reason', d::jsonb ->> 'permission', ''); end $$;
create function pg_temp.ex(p text) returns public.exams language sql security definer as $$ select e from public.exams e where title = p $$;
create function pg_temp.ntf(p text, k text) returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = ('a0000000-0000-0000-0000-0000000000' || p)::uuid and kind = k $$;
create function pg_temp.certs(p text) returns int language sql security definer as $$ select count(*)::int from public.certificates where status = p $$;
create function pg_temp.grade(p text) returns text language sql security definer as $$
  select data_snapshot ->> 'grade' from public.certificates where student_id = ('51000000-0000-0000-0000-0000000000' || p)::uuid and status = 'pending_signatures' $$;
create function pg_temp.sheet() returns text language sql security definer as $$ select string_agg(name, '|' order by position) from public.course_committee_members $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرفة أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلمة الدورة', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلمة ب', 'teacher.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلمة أخرى ب', 'teacher.c', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'ناجحة', 'student.a', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'راسبة', 'student.b', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'ابنة المشرفة', 'student.c', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000011', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000012', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000013', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a');
insert into public.guardian_students (guardian_id, student_id, relation) values
  ('a0000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000013', 'mother');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة', 'course');
insert into public.courses (id, circle_id, title, pass_mark) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'التأهيلية', 60)
  on conflict (circle_id) do update set id = excluded.id, pass_mark = 60;
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, start_date)
  select id, 'c1000000-0000-0000-0000-000000000001', current_date - 90 from public.students;
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000009', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":60}',
   '[{"min":90,"label":"ممتاز"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]');
insert into public.certificate_templates (id, name, kind, title, body, active) values
  ('ce000000-0000-0000-0000-000000000001', 'شهادة دورة', 'course_completion', 'شهادة', '{student} {grade}', true);

insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000006', 'مشرف الدورات', 'courses.sup', 'staff', '+970590000006'),
  ('a0000000-0000-0000-0000-000000000007', 'مشرف التحفيظ', 'hifz.sup', 'staff', '+970590000007'),
  ('a0000000-0000-0000-0000-000000000008', 'مدير بلا رقم', 'admin.two', 'staff', null);
update public.profiles set phone = '+97059000000' || right(id::text, 1), must_change_password = false where id::text like 'a0000000-0000-0000-0000-00000000000_' and username <> 'admin.two';
update public.profiles set must_change_password = false;
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000006', 'courses_supervisor'), ('a0000000-0000-0000-0000-000000000007', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000001', 'courses_supervisor'), ('a0000000-0000-0000-0000-000000000008', 'admin');
delete from public.guardian_students;
-- D288: معتمِد خطوة القسم (بلا رقم ولا دور قسم)
insert into public.profiles (id, full_name, username, account_kind, must_change_password) values ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'sec.one', 'staff', false);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000009', 'secretary');

create function pg_temp.go(t text, s text) returns void language plpgsql as $$ begin perform public.set_exam_status((pg_temp.ex(t)).id, s, (pg_temp.ex(t)).version); end $$;
create function pg_temp.q(p text, k text) returns text language sql security definer as $$
  select string_agg(status, ',' order by status desc) from public.staff_wa_queue where user_id = ('a0000000-0000-0000-0000-0000000000' || p)::uuid and kind = k $$;
create function pg_temp.claim(b text) returns jsonb language sql security definer as $$ select private.staff_wa_claim(b) $$;
create function pg_temp.msg(j jsonb, n text) returns jsonb language sql as $$ select x from jsonb_array_elements(j) x where x ->> 'name' = n $$;
create function pg_temp.render() returns void language sql security definer as $$ update public.certificates set status = 'rendering' where status = 'pending_signatures' $$;
create function pg_temp.issue(n int) returns void language sql security definer as $$
  select private.finalize_certificate(id, 'k', repeat('a', 64), 's', 'v1', now()) from (select id from public.certificates where status = 'rendering' order by id limit n) x $$;
create function pg_temp.cert_ids() returns uuid[] language sql security definer as $$ select array_agg(id) from public.certificates $$;
create temp table m (k text primary key, j jsonb); grant all on m to authenticated;

set local role authenticated;
select throws_ok('select 1 from public.staff_wa_queue', '42501', null, 'الصف لا يقرؤه أحد من المتصفح');
select throws_ok($$select public.admin_staff_wa_claim('b')$$, '42501', null, 'ولا يحجزه');
select pg_temp.login('03');
select lives_ok($$select public.create_course_exam('c1000000-0000-0000-0000-000000000001', 'النهائي', 'course_final', null, '{a0000000-0000-0000-0000-000000000003}', '{}', now())$$, 'اختبار الدورة');
select pg_temp.login('02');
select public.review_exam((pg_temp.ex('النهائي')).id, true, (pg_temp.ex('النهائي')).version);
select pg_temp.go('النهائي', 'scheduled');
select pg_temp.login('03');
select pg_temp.go('النهائي', 'scoring');
select public.submit_exam_scores((pg_temp.ex('النهائي')).id, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"total":96}},{"student_id":"51000000-0000-0000-0000-000000000012","scores":{"total":30}},{"student_id":"51000000-0000-0000-0000-000000000013","scores":{"total":70}}]');
select is(pg_temp.q('02', 'exam_scored'), null, 'لا رسالة قبل إنهاء الرصد');
select pg_temp.go('النهائي', 'scored');

-- 1) الرصد: مشرفة المركز
select is(pg_temp.q('02', 'exam_scored'), 'pending', 'مشرفة المركز في صف الواتساب');
insert into m values ('1', pg_temp.claim('b1'));
select is((select jsonb_array_length(j) from m where k = '1'), 1, 'رسالة واحدة');
select is((select pg_temp.msg(j, 'مشرفة أ') ->> 'phone' from m where k = '1'), '+970590000002', 'إلى رقمها');
select is((select pg_temp.msg(j, 'مشرفة أ') #> '{items,0}' from m where k = '1') - 'link' - 'certificates',
  '{"kind":"exam_scored","title":"النهائي","center":"مركز أ","exam_kind":"course_final","total":3,"passed":2}'::jsonb, 'باسم الاختبار والمركز وعدد الناجحين');
select is(pg_temp.claim('b1x'), '[]'::jsonb, 'ولا تُحجز مرتين');

-- تعطّل الخدمة ثم عودتها
reset role;
select private.staff_wa_result('b1', '[]', 'انقطاع');
update public.staff_wa_queue set due_at = now();
select is(jsonb_array_length(pg_temp.claim('b2')), 1, 'بعد التعطّل تُعاد');
select is(private.staff_wa_result('b2', '[]', null), 1, 'وتُسجَّل مرسلة');
set local role authenticated;
select is(pg_temp.q('02', 'exam_scored'), 'sent', 'الحالة مرسلة');

-- 2) الاعتماد: مشرف الدورات للعلم، والإدارة للشهادات
select pg_temp.login('02');
select lives_ok($$select public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version)$$, 'المشرفة تعتمد');
select pg_temp.login('09');
select public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version);
select is(pg_temp.ntf('06', 'exam_approved') || '/' || pg_temp.ntf('07', 'exam_approved'), '1/0', 'مشرف الدورات يُشعَر، لا مشرف التحفيظ');
select is(pg_temp.ntf('01', 'certificate_pending'), 1, 'والإدارة تُشعَر بالشهادات');
insert into m values ('2', pg_temp.claim('b3'));
select is((select jsonb_array_length(j) from m where k = '2'), 2, 'رسالة لكل شخص لا لكل دور');
select is((select string_agg(i ->> 'kind', ',' order by i ->> 'kind') from m, jsonb_array_elements(pg_temp.msg(j, 'مدير') -> 'items') i where k = '2'),
  'certificate_pending,exam_approved', 'صاحب دورين يصله الأمران في رسالة واحدة');
select is((select (i ->> 'certificates')::int from m, jsonb_array_elements(pg_temp.msg(j, 'مدير') -> 'items') i where k = '2' and i ->> 'kind' = 'certificate_pending'), 2, 'بعدد الشهادات');
select is(pg_temp.q('08', 'certificate_pending'), 'failed', 'ومن لا رقم له يبقى له الإشعار وحده');

-- 3) الصدور: إشعار واحد بعد آخر شهادة
select pg_temp.render();
select pg_temp.issue(1);
select is(pg_temp.ntf('02', 'certificates_issued'), 0, 'لا إشعار وشهادة باقية قيد الإصدار');
select pg_temp.issue(1);
select is(pg_temp.ntf('02', 'certificates_issued') || '/' || pg_temp.ntf('03', 'certificates_issued'), '1/1', 'ثم إشعار واحد لمشرفة المركز والمعلمة');
insert into m values ('3', pg_temp.claim('b4'));
select is((select pg_temp.msg(j, 'معلمة الدورة') #>> '{items,0,certificates}' from m where k = '3'), '2', 'بعدد ما صدر');

-- 4) الرفض يصل المعلمة أيضاً
reset role;
update public.certificates set status = 'pending_signatures', issued_at = null, pdf_key = null, pdf_sha256 = null, seal = null, key_id = null;
set local role authenticated;
select pg_temp.login('01');
select lives_ok($$select public.reject_certificates(pg_temp.cert_ids(), 'الاسم ناقص')$$, 'الإدارة ترفض');
select is(pg_temp.ntf('03', 'certificate_rejected') || '/' || pg_temp.ntf('02', 'certificate_rejected'), '2/2', 'لكل من المعلمة والمشرفة');
insert into m values ('4', pg_temp.claim('b5'));
select is((select jsonb_array_length(pg_temp.msg(j, 'معلمة الدورة') -> 'items') || '/' || (pg_temp.msg(j, 'معلمة الدورة') #>> '{items,0,certificates}') from m where k = '4'), '1/2', 'في بند واحد بعددها');

-- 5) ما فات أوانه لا يُرسل
select pg_temp.login('01');
select public.reopen_exam((pg_temp.ex('النهائي')).id, 'تصحيح', (pg_temp.ex('النهائي')).version);
select pg_temp.go('النهائي', 'scoring');
select pg_temp.login('03');
select pg_temp.go('النهائي', 'scored');
select pg_temp.login('02');
select public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version);
select pg_temp.login('09');
select public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version);
select pg_temp.claim('b6') is not null;
select is(pg_temp.q('02', 'exam_scored'), 'sent,cancelled', 'اعتُمد قبل الإرسال فلا تُرسل');
select * from finish();
rollback;
