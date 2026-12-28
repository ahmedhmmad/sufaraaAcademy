-- spec/119 (D280): لجنة اختبار الدورة من أي مركز أو باسم خارجي، وإشعار المشرف، وطلب الشهادات عند الاعتماد
begin;
select plan(40);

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

create function pg_temp.mk(t text, c text, x text default '{}') returns text language sql as $$
  select pg_temp.err(format($q$select public.create_course_exam('c1000000-0000-0000-0000-000000000001', %L, 'course_final', 'e1000000-0000-0000-0000-000000000009', %L, %L, now())$q$, t, c, x)) $$;

set local role authenticated;
-- الاختيار والإنشاء
select pg_temp.login('04');
select is(pg_temp.err($$select public.course_exam_staff('c1000000-0000-0000-0000-000000000001')$$), 'forbidden|exams.create', 'معلمة مركز آخر لا ترى قائمة الاختيار');
select is(pg_temp.mk('دخيلة', '{a0000000-0000-0000-0000-000000000004}'), 'forbidden|exams.create', 'ولا تنشئ اختباراً لدورة ليست لها');
select pg_temp.login('03');
select is((public.course_exam_staff('c1000000-0000-0000-0000-000000000001') -> 0 ->> 'user_id'), 'a0000000-0000-0000-0000-000000000003', 'معلمة الدورة أولاً');
select ok(public.course_exam_staff('c1000000-0000-0000-0000-000000000001') @> '[{"user_id":"a0000000-0000-0000-0000-000000000004","group":3,"centers":"مركز ب"}]', 'ومعلمو المراكز الأخرى متاحون');
select ok(not public.course_exam_staff('c1000000-0000-0000-0000-000000000001') @> '[{"user_id":"a0000000-0000-0000-0000-000000000011"}]', 'ولا طلاب في القائمة');
select is(pg_temp.mk('فارغ', '{}'), 'validation_failed|committee_required', 'لا اختبار بلا لجنة');
select is(pg_temp.mk('طالبة', '{a0000000-0000-0000-0000-000000000011}'), 'invalid_state|committee_member_not_staff', 'الطالبة لا تكون عضواً');
select is(pg_temp.mk('وحدها', '{a0000000-0000-0000-0000-000000000003}'), 'ok', 'معلمة الدورة وحدها لجنة');
select is(pg_temp.mk('خارجي', '{}', '{ "د. ضيفة" }'), 'ok', 'أسماء خارجية فقط');
select is((pg_temp.ex('خارجي')).examiner_id, 'a0000000-0000-0000-0000-000000000003'::uuid, 'وترصد عنها معلمة الدورة');
select is(pg_temp.mk('النهائي', '{a0000000-0000-0000-0000-000000000003,a0000000-0000-0000-0000-000000000004}', '{"د. ضيفة"}'), 'ok', 'لجنة من مركزين واسم خارجي');
select is((pg_temp.ex('النهائي')).status, 'scheduled', 'إنشاء المعلمة جاهز بلا انتظار (D296)');
select is(pg_temp.ntf('04', 'exam_assigned'), 1, 'والعضو يُشعَر فوراً');

-- المشرفة تعتمد الإنشاء بعد تعديل اللجنة
select pg_temp.login('04');
select is(pg_temp.err(format($$select public.set_course_exam_committee(%L, '{a0000000-0000-0000-0000-000000000004}', 1)$$, (pg_temp.ex('النهائي')).id)), 'forbidden|exams.create', 'العضو لا يغيّر اللجنة');
select pg_temp.login('02');
select lives_ok($$select public.set_course_exam_committee((pg_temp.ex('النهائي')).id, '{a0000000-0000-0000-0000-000000000003,a0000000-0000-0000-0000-000000000005}', (pg_temp.ex('النهائي')).version, '{"د. ضيفة"}')$$, 'المشرفة تعدّل اللجنة');
select is((pg_temp.ex('النهائي')).status, 'scheduled', 'وتعديلها لا يغيّر الحالة');
select is(pg_temp.ntf('05', 'exam_assigned'), 1, 'العضو من المركز الآخر يُشعَر');
select is(pg_temp.err(format($$select public.review_exam(%L, true, %s)$$, (pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version)), 'invalid_state|exam_not_pending_approval', 'ولا خطوة اعتماد إنشاء');

-- عضو من مركز آخر يرصد؛ والمستبعد لا
select pg_temp.login('04');
select is((select count(*)::int from public.exams where title = 'النهائي'), 0, 'المستبعدة لا ترى الاختبار');
select is(pg_temp.err(format($$select public.set_exam_status(%L, 'scoring', %s)$$, (pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version)), 'forbidden|exams.create', 'ولا تبدأ الرصد');
select pg_temp.login('05');
select is((select count(*)::int from public.exams), 1, 'العضو يرى اختبار لجنته وحده');
select is((select count(*)::int from public.students), 0, 'ولا يرى طلاب المركز');
select is(jsonb_array_length(public.exam_committee_names((pg_temp.ex('النهائي')).id)), 2, 'ويرى أسماء زملائه في اللجنة');
select is(public.exam_committee_names((pg_temp.ex('وحدها')).id), '[]'::jsonb, 'لا لجان غيره');
select lives_ok($$select public.set_exam_status((pg_temp.ex('النهائي')).id, 'scoring', (pg_temp.ex('النهائي')).version)$$, 'ويبدأ الرصد');
select lives_ok($$select public.submit_exam_scores((pg_temp.ex('النهائي')).id, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"t":95}},{"student_id":"51000000-0000-0000-0000-000000000012","scores":{"t":30}},{"student_id":"51000000-0000-0000-0000-000000000013","scores":{"t":70}}]')$$, 'ويرصد');
select is(pg_temp.ntf('02', 'exam_scored'), 0, 'لا إشعار قبل إنهاء الرصد');
select lives_ok($$select public.set_exam_status((pg_temp.ex('النهائي')).id, 'scored', (pg_temp.ex('النهائي')).version)$$, 'وينهيه');
select is(pg_temp.ntf('02', 'exam_scored'), 1, 'المشرفة تُشعَر بالنتائج');
select is(pg_temp.err(format($$select public.approve_exam(%L, %s)$$, (pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version)), 'forbidden|exams.approve', 'والعضو لا يعتمد');

-- الاعتماد يطلب الشهادات
select pg_temp.login('02');
select is(public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version) -> 'certificates', '{"requested":1,"skipped":1}'::jsonb, 'طلب للناجحة، وابنة المشرفة تُتخطى (SoD-6) ولا يفشل الاعتماد');
select is(pg_temp.certs('pending_signatures'), 1, 'والراسبة بلا طلب');
select is(pg_temp.ntf('01', 'certificate_pending'), 1, 'إشعار واحد للإدارة');
select is(pg_temp.sheet(), 'معلمة أخرى ب|معلمة الدورة|د. ضيفة', 'اللجنة في كشف الدورة');
select pg_temp.login('01');
select lives_ok($$select public.request_exam_certificates((pg_temp.ex('النهائي')).id, '{51000000-0000-0000-0000-000000000013}')$$, 'الإدارة تطلب للمتبقية');
select is((select x ->> 'state' from jsonb_array_elements(public.course_states()) x), 'running', 'اختبار آخر غير معتمد يُبقي الدورة قائمة');

-- إعادة الفتح ترفض المعلَّق وتطلبه من جديد بالتقدير المصحّح
select lives_ok($$select public.reopen_exam((pg_temp.ex('النهائي')).id, 'تصحيح', (pg_temp.ex('النهائي')).version)$$, 'إعادة الفتح');
select is(pg_temp.certs('pending_signatures') || '/' || pg_temp.certs('rejected'), '0/2', 'الطلبات المعلّقة تُرفض');
do $$ begin
  perform public.set_exam_status((pg_temp.ex('النهائي')).id, 'scoring', (pg_temp.ex('النهائي')).version);
  perform public.submit_exam_scores((pg_temp.ex('النهائي')).id, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"t":65}}]');
  perform public.set_exam_status((pg_temp.ex('النهائي')).id, 'scored', (pg_temp.ex('النهائي')).version);
end $$;
select is(public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version) -> 'certificates', '{"requested":2,"skipped":0}'::jsonb, 'الاعتماد التالي يطلبها كلها');
select is(pg_temp.grade('11'), 'مقبول', 'بالتقدير المصحّح');
select * from finish();
rollback;
