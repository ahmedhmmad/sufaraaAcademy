-- spec/126: «بانتظار إجرائي» يتبع المسار: مشرف المركز، ثم مدير القسم، ثم الإدارة للشهادات
begin;
select plan(26);

create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-0000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p text) returns text language plpgsql as $$
declare d text; m text; begin execute p; return 'ok';
exception when others then get stacked diagnostics d = pg_exception_detail, m = message_text; return m || '|' || coalesce(d::jsonb ->> 'reason', d::jsonb ->> 'permission', ''); end $$;
create function pg_temp.ex() returns public.exams language sql security definer as $$ select e from public.exams e where title = 'النهائي' $$;
create function pg_temp.pending(k text) returns int language sql as $$
  select count(*)::int from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = k $$;
create function pg_temp.ntf(p text, k text) returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = ('a0000000-0000-0000-0000-0000000000' || p)::uuid and kind = k $$;
create function pg_temp.go(s text) returns void language plpgsql as $$ begin perform public.set_exam_status((pg_temp.ex()).id, s, (pg_temp.ex()).version); end $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, must_change_password) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية', 'director', 'staff', false),
  ('a0000000-0000-0000-0000-000000000002', 'مشرفة أ', 'sup.a', 'staff', false),
  ('a0000000-0000-0000-0000-000000000003', 'معلمة الدورة', 'teacher.a', 'staff', false),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف الدورات', 'courses.sup', 'staff', false),
  ('a0000000-0000-0000-0000-000000000007', 'مشرف التحفيظ', 'hifz.sup', 'staff', false),
  ('a0000000-0000-0000-0000-000000000011', 'ناجحة', 'student.a', 'student', false);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'academy_director'),
  ('a0000000-0000-0000-0000-000000000006', 'courses_supervisor'),
  ('a0000000-0000-0000-0000-000000000007', 'hifz_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000011', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة', 'course');
insert into public.courses (id, circle_id, title, pass_mark) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'التأهيلية', 60)
  on conflict (circle_id) do update set id = excluded.id, pass_mark = 60;
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, start_date)
  select id, 'c1000000-0000-0000-0000-000000000001', current_date - 90 from public.students where id = '51000000-0000-0000-0000-000000000011';
insert into public.certificate_templates (id, name, kind, title, body, active) values
  ('ce000000-0000-0000-0000-000000000001', 'شهادة دورة', 'course_completion', 'شهادة', '{student} {grade}', true);

set local role authenticated;
select pg_temp.login('03');
select public.create_course_exam('c1000000-0000-0000-0000-000000000001', 'النهائي', 'course_final', null, '{a0000000-0000-0000-0000-000000000003}', '{}', now());

-- 1) اعتماد الإنشاء: مشرفة المركز وحدها
select pg_temp.login('02');
select is(pg_temp.pending('exam'), 1, 'الإنشاء عند مشرفة المركز');
select pg_temp.login('06');
select is(pg_temp.pending('exam'), 0, 'لا عند مشرف الدورات');
select pg_temp.login('01');
select is(pg_temp.pending('exam'), 0, 'ولا عند مدير الأكاديمية');

select pg_temp.login('02');
select public.review_exam((pg_temp.ex()).id, true, (pg_temp.ex()).version);
select pg_temp.go('scheduled');
select pg_temp.login('03');
select pg_temp.go('scoring');
select public.submit_exam_scores((pg_temp.ex()).id, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"total":96}}]');
select pg_temp.go('scored');

-- 2) الرصد: مشرفة المركز
select pg_temp.login('06');
select is(pg_temp.pending('exam'), 0, 'المرصود لا يظهر لمدير القسم');
select pg_temp.login('02');
select is(pg_temp.pending('exam'), 1, 'المرصود عند مشرفة المركز');
select is((public.approve_exam((pg_temp.ex()).id, (pg_temp.ex()).version)) ->> 'status', 'pending_department', 'اعتمادها يرسله إلى القسم');
select is(pg_temp.pending('exam'), 0, 'وخرج من قائمتها');
select is(pg_temp.err(format('select public.approve_exam(%L, %s)', (pg_temp.ex()).id, (pg_temp.ex()).version)),
  'forbidden|exams.approve', 'ولا تعتمد خطوة القسم');
select is(pg_temp.ntf('06', 'exam_department') || '/' || pg_temp.ntf('07', 'exam_department'), '1/0', 'إشعار مشرف الدورات وحده');
select pg_temp.login('01');
select is(pg_temp.pending('exam') + pg_temp.pending('certificate'), 0, 'لا شيء لمدير الأكاديمية بعد');

-- 3) القسم يعيد ثم يعتمد
select pg_temp.login('06');
select is(pg_temp.pending('exam'), 1, 'عند مشرف الدورات');
select is((public.return_exam((pg_temp.ex()).id, 'راجعوا الدرجة', (pg_temp.ex()).version)) ->> 'status', 'scored', 'الإعادة إلى المركز');
select pg_temp.login('02');
select is(pg_temp.pending('exam') || '/' || pg_temp.ntf('02', 'exam_returned'), '1/1', 'عاد إليها بإشعار');
select is((public.return_exam((pg_temp.ex()).id, 'تصحيح الرصد', (pg_temp.ex()).version)) ->> 'status', 'reopened', 'ومنها إلى الرصد');
select pg_temp.login('03');
select pg_temp.go('scoring');
select pg_temp.go('scored');
select pg_temp.login('02');
select public.approve_exam((pg_temp.ex()).id, (pg_temp.ex()).version);
select pg_temp.login('06');
select lives_ok(format('select public.approve_exam(%L, %s)', (pg_temp.ex()).id, (pg_temp.ex()).version), 'مشرف الدورات يعتمد');
select is((pg_temp.ex()).status, 'approved', 'معتمد');

-- 4) الشهادات عند الإدارة
select pg_temp.login('01');
select is(pg_temp.pending('certificate'), 1, 'الشهادة عند مدير الأكاديمية');
select is(pg_temp.pending('exam'), 0, 'ولا اختبار في قائمته');

-- 5) بلا مشرف مركز: ينتقل إلى القسم
reset role;
update public.center_memberships set active = false where role = 'center_supervisor';
select is((select string_agg(u::text, ',') from private.center_turn_users('c0000000-0000-0000-0000-00000000000a', 'course', null) u),
  'a0000000-0000-0000-0000-000000000006', 'بلا مشرف: مدير القسم');

-- 6) اختبار برنامج بلجنة: المركز، ثم مشرف التحفيظ، ثم الشهادة عند الإدارة
update public.center_memberships set active = true where role = 'center_supervisor';
insert into public.circles (id, center_id, name, type, programs) values
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz', array['arabic_reading', 'tajweed_improvement']);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000002', 'arabic_reading', current_date - 90);
create temp table px (id uuid); grant all on px to authenticated;
create function pg_temp.px() returns text language plpgsql security definer as $$ begin return (
  select e.status || '/' || c.status from public.exams e join public.certificates c on c.related_entity_id = e.id where e.id = (select id from px)); end $$;
create function pg_temp.cert() returns uuid language plpgsql security definer as $$ begin return (
  select id from public.certificates where related_entity_id = (select id from px)); end $$;
set local role authenticated;
select pg_temp.login('01');
select public.set_program_exam_template('arabic_reading', 60, '[{"min":0,"label":"راسب"},{"min":60,"label":"جيد"}]');
select pg_temp.login('03');
insert into px select (public.create_program_exam('c1000000-0000-0000-0000-000000000002', 'اختبار القراءة',
  '[{"student_id":"51000000-0000-0000-0000-000000000011","next_program":"tajweed_improvement"}]',
  array['a0000000-0000-0000-0000-000000000003']::uuid[]) ->> 'id')::uuid;
select public.submit_exam_scores((select id from px), '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"mark":80}}]');
select public.submit_program_exam((select id from px), (select version from public.exams where id = (select id from px)));
select pg_temp.login('02');
select is(pg_temp.pending('exam'), 1, 'كشف البرنامج في قائمة مشرفة المركز');
select is(public.center_approve_certificates(array[pg_temp.cert()]), 1, 'تعتمده');
select is(pg_temp.px(), 'pending_department/pending_department', 'وينتظر مدير القسم، لا الإدارة');
select pg_temp.login('01');
select is(pg_temp.pending('certificate'), 1, 'لا شهادة جديدة لمدير الأكاديمية بعد');
select pg_temp.login('07');
select is(pg_temp.pending('exam'), 1, 'عند مشرف التحفيظ');
select public.approve_exam((select id from px), (select version from public.exams where id = (select id from px)));
select is(pg_temp.px(), 'approved/pending_signatures', 'اعتماده يرسل الشهادة إلى الإدارة');
select pg_temp.login('01');
select is(pg_temp.pending('certificate'), 2, 'وصلت مدير الأكاديمية');

select * from finish();
rollback;
