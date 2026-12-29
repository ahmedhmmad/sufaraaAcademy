-- spec/130 (D296): اختيار طالب المركز بالاسم، وضم طالب مركز آخر، واختبار الدورة بلا اعتماد إنشاء، وأسبوع الدورة عبر المزامنة
begin;
select plan(66);

create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-0000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p text) returns text language plpgsql as $$
declare d text; m text; begin execute p; return 'ok';
exception when others then get stacked diagnostics d = pg_exception_detail, m = message_text; return m || '|' || coalesce(d::jsonb ->> 'reason', d::jsonb ->> 'permission', d::jsonb -> 'fields' ->> 0, ''); end $$;
create function pg_temp.names(q text) returns text language sql as $$
  select coalesce(string_agg(x ->> 'full_name', '|' order by x ->> 'full_name'), '') from jsonb_array_elements(public.course_center_students('c1000000-0000-0000-0000-000000000001', q) -> 'items') x $$;
create function pg_temp.req() returns public.transfer_requests language sql security definer as $$
  select r from public.transfer_requests r order by requested_at desc, id limit 1 $$;
create function pg_temp.enr(p text) returns text language sql security definer as $$
  select string_agg(c.name || ':' || e.status, '|' order by c.name) from public.enrollments e join public.circles c on c.id = e.circle_id
   where e.student_id = ('51000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.home(p text) returns text language sql security definer as $$
  select c.name from public.students s join public.centers c on c.id = s.home_center_id where s.id = ('51000000-0000-0000-0000-0000000000' || p)::uuid $$;
create function pg_temp.ntf(p text, k text) returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = ('a0000000-0000-0000-0000-0000000000' || p)::uuid and kind = k $$;
create function pg_temp.pend(k text) returns int language sql as $$
  select count(*)::int from jsonb_array_elements(public.my_pending_actions()) x where x ->> 'kind' = k $$;
create function pg_temp.ex(t text) returns public.exams language sql security definer as $$ select e from public.exams e where title = t $$;
create function pg_temp.st(t text, s text) returns text language sql as $$
  select pg_temp.err(format('select public.set_exam_status(%L, %L, %s)', (pg_temp.ex(t)).id, s, (pg_temp.ex(t)).version)) $$;
create function pg_temp.certs() returns int language sql security definer as $$ select count(*)::int from public.certificates where status = 'pending_signatures' $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000c', 'مركز ج', 'CC', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, phone, must_change_password) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية', 'director', 'staff', null, null, false),
  ('a0000000-0000-0000-0000-000000000002', 'مشرفة أ', 'sup.a', 'staff', null, null, false),
  ('a0000000-0000-0000-0000-000000000003', 'معلمة الدورة', 'teacher.a', 'staff', null, null, false),
  ('a0000000-0000-0000-0000-000000000004', 'معلمة التحفيظ', 'teacher.h', 'staff', null, null, false),
  ('a0000000-0000-0000-0000-000000000005', 'مشرفة ب', 'sup.b', 'staff', null, null, false),
  ('a0000000-0000-0000-0000-000000000006', 'مشرفة الدورات', 'courses.sup', 'staff', null, null, false),
  ('a0000000-0000-0000-0000-000000000007', 'مشرفة ج', 'sup.c', 'staff', null, null, false),
  ('a0000000-0000-0000-0000-000000000011', 'فاطمة عبد الله أحمد', 'student.a', 'student', 'f', '+201000000001', false),
  ('a0000000-0000-0000-0000-000000000012', 'مريم إبراهيم', 'student.b', 'student', 'f', null, false),
  ('a0000000-0000-0000-0000-000000000013', 'سالم علي', 'student.c', 'student', 'm', null, false),
  ('a0000000-0000-0000-0000-000000000014', 'هدى موقوفة', 'student.d', 'student', 'f', null, false),
  ('a0000000-0000-0000-0000-000000000015', 'آمنة من ب', '29901010000015', 'student', 'f', null, false),
  ('a0000000-0000-0000-0000-000000000016', 'ليلى من ب', '29901010000016', 'student', 'f', null, false);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'academy_director'), ('a0000000-0000-0000-0000-000000000006', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000c', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, status)
  select ('51000000-0000-0000-0000-0000000000' || n)::uuid, ('a0000000-0000-0000-0000-0000000000' || n)::uuid,
         case when n in ('15', '16') then 'c0000000-0000-0000-0000-00000000000b' else 'c0000000-0000-0000-0000-00000000000a' end::uuid,
         case when n = '14' then 'suspended' else 'active' end
    from unnest(array['11', '12', '13', '14', '15', '16']) n;
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة', 'course', 'f'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000c', 'حلقة ج', 'hifz', 'mixed');
insert into public.courses (id, circle_id, title, pass_mark) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'التأهيلية', 60)
  on conflict (circle_id) do update set id = excluded.id, pass_mark = 60;
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90),
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000002', current_date - 60),
  ('51000000-0000-0000-0000-000000000015', 'c1000000-0000-0000-0000-000000000003', current_date - 60),
  ('51000000-0000-0000-0000-000000000016', 'c1000000-0000-0000-0000-000000000003', current_date - 60);
insert into public.certificate_templates (id, name, kind, title, body, active) values
  ('ce000000-0000-0000-0000-000000000001', 'شهادة دورة', 'course_completion', 'شهادة', '{student} {grade}', true);

set local role authenticated;
-- ---------------------------------------------------------------- (1) الاختيار بالاسم
select pg_temp.login('04');
select is(pg_temp.err($$select public.course_center_students('c1000000-0000-0000-0000-000000000001')$$), 'forbidden|students.teacher_edit', 'معلمة ليست للدورة لا ترى القائمة');
select is(pg_temp.err($$select public.course_center_students('c1000000-0000-0000-0000-000000000002')$$), 'ok', 'وحلقة التحفيظ لها القائمة (D300)');
select is(pg_temp.err($$select public.enroll_course_students('c1000000-0000-0000-0000-000000000002', '{51000000-0000-0000-0000-000000000012}')$$), 'invalid_state|circle_not_course', 'ولا تسجيل بها');
select pg_temp.login('03');
select is(pg_temp.names(null), 'فاطمة عبد الله أحمد|مريم إبراهيم', 'النشطات من المركز وبنوع الدورة، بلا موقوفة ولا مركز آخر');
select is(pg_temp.names('عبدالله فاطمه'), 'فاطمة عبد الله أحمد', 'البحث بأي كلمات من الاسم، بلا أثر للهمزة والتاء والمسافة');
select is(pg_temp.names('ابراهيم'), 'مريم إبراهيم', 'وبلا همزة');
select is(pg_temp.names('آمنة'), '', 'طالبة المركز الآخر لا تظهر بالاسم');
select is((select string_agg(distinct k, ',' order by k) from jsonb_array_elements(public.course_center_students('c1000000-0000-0000-0000-000000000001') -> 'items') x, jsonb_object_keys(x) k), 'full_name,gender,id', 'الاسم والجنس وحدهما');
select is(pg_temp.err($$select public.enroll_course_students('c1000000-0000-0000-0000-000000000001', '{}')$$), 'validation_failed|students', 'لا تسجيل بلا اختيار');
select is(pg_temp.err($$select public.enroll_course_students('c1000000-0000-0000-0000-000000000001', '{51000000-0000-0000-0000-000000000012,51000000-0000-0000-0000-000000000015}')$$), 'forbidden|enrollments.manage', 'طالبة المركز الآخر تُرفض');
select is(pg_temp.enr('12'), null, 'والرفض يلغي الدفعة كلها');
select is(public.enroll_course_students('c1000000-0000-0000-0000-000000000001', '{51000000-0000-0000-0000-000000000011,51000000-0000-0000-0000-000000000012}'), '{"enrolled":2}'::jsonb, 'تسجيل المختارتين');
select is(public.enroll_course_students('c1000000-0000-0000-0000-000000000001', '{51000000-0000-0000-0000-000000000011}'), '{"enrolled":0}'::jsonb, 'وإعادة الإرسال لا تكرر');
select is(pg_temp.enr('11'), 'حلقة أ:active|دورة:active', 'وتبقى في حلقتها');
select is(pg_temp.names(null), '', 'المسجَّلة تخرج من القائمة');

-- ---------------------------------------------------------------- (2) الضم
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000001', '29901010000015') ->> 'reason', 'other_center', 'المطابقة التامة تدل على طالبة المركز الآخر');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000001', '29901010000015') -> 'student' ->> 'center', 'مركز ب', 'باسم مركزها');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000001', '2990101000001'), '{"found":false}'::jsonb, 'ولا نتيجة برقم ناقص');
select pg_temp.login('04');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000002', '29901010000015') ->> 'reason', 'other_center_transfer', 'وفي حلقة التحفيظ يُطلب نقلها (D300)');
select is(pg_temp.err($$select public.request_course_join('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000015', 'رغبتها')$$), 'forbidden|students.teacher_edit', 'غير معلمة الدورة لا تطلب الضم');
select pg_temp.login('03');
select is(pg_temp.err($$select public.request_course_join('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000013', 'سبب')$$), 'invalid_state|student_in_same_center', 'طالب المركز يُسجَّل ولا يُضم');
select is(pg_temp.err($$select public.request_course_join('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000015', ' ')$$), 'validation_failed|reason', 'السبب إلزامي');
select is(pg_temp.err($$select public.request_course_join('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000015', 'رغبتها في الدورة')$$), 'ok', 'طلب الضم');
select is(pg_temp.err($$select public.request_course_join('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000015', 'رغبتها في الدورة')$$), 'conflict|join_request_pending', 'ولا يتكرر');
select is(public.teacher_find_student('c1000000-0000-0000-0000-000000000001', '29901010000015') ->> 'reason', 'join_request_pending', 'والبحث يقول إنه قائم');
select is(pg_temp.err(format('select public.decide_transfer_request(%L, true)', (pg_temp.req()).id)), 'forbidden|enrollments.manage', 'المعلمة لا توافق على طلبها');
select is(public.my_transfer_requests() -> 0 ->> 'from', 'مركز ب', '«من» اسم المركز');
select pg_temp.login('02');
select is(pg_temp.pend('transfer'), 0, 'لا يصل مشرفة الدورة قبل مركز الطالبة');
select is(pg_temp.err(format('select public.decide_transfer_request(%L, true)', (pg_temp.req()).id)), 'forbidden|enrollments.manage', 'ولا توافق قبله');
select pg_temp.login('05');
select is(pg_temp.pend('transfer') || '/' || pg_temp.ntf('05', 'transfer_request'), '1/1', 'عند مشرفة مركز الطالبة وبإشعار');
select is(public.decide_transfer_request((pg_temp.req()).id, true) ->> 'status', 'pending_target', 'موافقتها ترسله لمركز الدورة');
select is(pg_temp.enr('15'), 'حلقة ب:active', 'ولا تسجيل بعد');
select pg_temp.login('02');
select is(pg_temp.pend('transfer') || '/' || pg_temp.ntf('02', 'transfer_request'), '1/1', 'عند مشرفة مركز الدورة وبإشعار');
select is(public.decide_transfer_request((pg_temp.req()).id, true) ->> 'status', 'approved', 'والموافقة الثانية تنفّذ');
select is(pg_temp.enr('15') || '|' || pg_temp.home('15'), 'حلقة ب:active|دورة:active|مركز ب', 'انضمت وبقيت في حلقتها ومركزها');
select is((select count(*)::int from public.students where id = '51000000-0000-0000-0000-000000000015'), 1, 'مشرفة مركز الدورة تقرأ المنضمة');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000015' and circle_id = 'c1000000-0000-0000-0000-000000000001'), 1, 'وتسجيلها');
select is((select count(*)::int from public.students where id = '51000000-0000-0000-0000-000000000016'), 0, 'ولا تقرأ غيرها من مركز ب');
reset role;
select ok(not private.has_student_perm_for('a0000000-0000-0000-0000-000000000002', 'students.edit', '51000000-0000-0000-0000-000000000015', 'aal2'), 'ولا تعدّل بياناتها');
set local role authenticated;
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000016', 'c1000000-0000-0000-0000-000000000001')$$), 'forbidden|cross_center_enrollment', 'ولا تضم طالبة أخرى بلا طلب');
select pg_temp.login('03');
select is(pg_temp.err(format('select public.request_student_transfer(%L, %L, p_reason => %L)', (select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000015' and circle_id = 'c1000000-0000-0000-0000-000000000001'), 'c1000000-0000-0000-0000-000000000002', 'نقل')), 'invalid_state|student_from_other_center', 'ومعلمة الدورة لا تنقلها من مركزها');
-- الرفض والإلغاء
select public.request_course_join('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000016', 'رغبتها');
select is(public.cancel_transfer_request((select id from public.transfer_requests where student_id = '51000000-0000-0000-0000-000000000016' and status = 'pending')) ->> 'status', 'cancelled', 'المعلمة تلغي طلبها');
select public.request_course_join('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000016', 'رغبتها');
select pg_temp.login('05');
select is(public.decide_transfer_request((select id from public.transfer_requests where student_id = '51000000-0000-0000-0000-000000000016' and status = 'pending'), false, 'وقتها لا يسمح') ->> 'status', 'rejected', 'ومركز الطالبة يرفض');
select is(pg_temp.enr('16'), 'حلقة ب:active', 'ولا أثر للمرفوض');
-- نقل المنضمة من مركزها يبقي دورتها
select public.request_student_transfer((select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000015' and circle_id = 'c1000000-0000-0000-0000-000000000003'), 'c1000000-0000-0000-0000-000000000004', p_reason => 'انتقلت');
select pg_temp.login('07');
select public.decide_transfer_request((select id from public.transfer_requests where student_id = '51000000-0000-0000-0000-000000000015' and status = 'pending_target'), true);
select is(pg_temp.enr('15') || '|' || pg_temp.home('15'), 'حلقة ب:transferred|حلقة ج:active|دورة:active|مركز ج', 'نقلها إلى مركز ثالث لا ينهي الدورة');

-- ---------------------------------------------------------------- (3) اختبار الدورة
select pg_temp.login('03');
select is(pg_temp.err($$select public.create_course_exam('c1000000-0000-0000-0000-000000000001', 'النهائي', 'course_final', null, '{a0000000-0000-0000-0000-000000000003,a0000000-0000-0000-0000-000000000004}')$$), 'ok', 'المعلمة تنشئ بلا موعد');
select ok((pg_temp.ex('النهائي')).status = 'scheduled' and (pg_temp.ex('النهائي')).scheduled_at is not null, 'جاهز للرصد');
select is(pg_temp.ntf('04', 'exam_assigned'), 1, 'والعضو يُشعَر');
select is((select (x ->> 'can_edit') || '/' || (x ->> 'can_score') || '/' || (x ->> 'candidates') || '/' || (x ->> 'late_students') from jsonb_array_elements(public.my_course_exams()) x), 'true/true/3/0', 'اختباراتي وما يحق لي');
select is(pg_temp.err(format('select public.set_exam_candidates(%L, %L, %s)', (pg_temp.ex('النهائي')).id, '{51000000-0000-0000-0000-000000000011,51000000-0000-0000-0000-000000000013}', (pg_temp.ex('النهائي')).version)), 'forbidden|exams.create', 'لا يُختبر من ليس في الدورة');
select is(pg_temp.err(format('select public.set_exam_candidates(%L, %L, %s)', (pg_temp.ex('النهائي')).id, '{51000000-0000-0000-0000-000000000011,51000000-0000-0000-0000-000000000015}', (pg_temp.ex('النهائي')).version)), 'ok', 'والمنضمة تُختبر');
select is(pg_temp.err($$select public.create_course_exam('c1000000-0000-0000-0000-000000000001', 'خطأ', 'course_test', null, '{a0000000-0000-0000-0000-000000000003}')$$), 'ok', 'اختبار أُنشئ خطأً');
select is(pg_temp.st('خطأ', 'cancelled'), 'ok', 'وتلغيه المعلمة قبل الرصد');
select pg_temp.login('04');
select is((select (x ->> 'can_edit') || '/' || (x ->> 'can_score') from jsonb_array_elements(public.my_course_exams()) x), 'false/true', 'العضو يرصد ولا يعدّل');
select is(pg_temp.st('النهائي', 'cancelled'), 'forbidden|exams.create', 'ولا يلغي');
select pg_temp.login('03');
select is(pg_temp.st('النهائي', 'scoring'), 'ok', 'بدء الرصد');
select is(pg_temp.st('النهائي', 'cancelled'), 'forbidden|exams.create', 'ولا إلغاء بعده');
select public.submit_exam_scores((pg_temp.ex('النهائي')).id, '[{"student_id":"51000000-0000-0000-0000-000000000011","scores":{"total":96}},{"student_id":"51000000-0000-0000-0000-000000000015","scores":{"total":80}}]');
select is(pg_temp.st('النهائي', 'scored'), 'ok', 'والإرسال للاعتماد');
select pg_temp.login('02');
select is(public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version) ->> 'status', 'pending_department', 'مشرفة المركز');
select is(pg_temp.certs(), 0, 'ولا شهادة قبل مشرفة الدورات');
select pg_temp.login('06');
select is(public.approve_exam((pg_temp.ex('النهائي')).id, (pg_temp.ex('النهائي')).version) -> 'certificates', '{"requested":2,"skipped":0}'::jsonb, 'مشرفة الدورات تطلب الشهادتين');
-- التحفيظ كما كان
reset role;
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000008', 'جزء', 'juz_test', 1, '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"pass_mark":60}', '[{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]');
set local role authenticated;
select pg_temp.login('04');
select is(public.create_exam('جزء عم', 'juz_test', 'e1000000-0000-0000-0000-000000000008', 'a0000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-000000000002') ->> 'status', 'pending_approval', 'اختبار التحفيظ يبقى بانتظار المشرف');

-- ---------------------------------------------------------------- (4) أسبوع الدورة عبر المزامنة
reset role;
insert into public.devices (id, user_id, platform, public_key) values
  ('de000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'android', 'k');
set local role authenticated;
select pg_temp.login('03');
create function pg_temp.push(op text, v jsonb) returns text language sql as $$
  select x ->> 'status' from jsonb_array_elements(public.apply_sync_ops('de000000-0000-0000-0000-000000000001', jsonb_build_array(jsonb_build_object(
    'op_id', op, 'op_type', 'course_week.record', 'payload', v))) -> 'results') x $$;
create function pg_temp.wk() returns jsonb language sql as $$
  select x -> 'course_week' from jsonb_array_elements(public.teacher_offline_snapshot() -> 'circles') x where x ->> 'id' = 'c1000000-0000-0000-0000-000000000001' $$;
create function pg_temp.body(l text, v int) returns jsonb language sql as $$
  select jsonb_build_object('p_circle', 'c1000000-0000-0000-0000-000000000001', 'p_week_end', (now() at time zone 'UTC')::date, 'p_lessons', l, 'p_surah', 2, 'p_sessions', 3, 'p_base_version', v,
    'p_items', '[{"student_id":"51000000-0000-0000-0000-000000000011","days_present":3,"days_absent":0},{"student_id":"51000000-0000-0000-0000-000000000012","days_present":1,"days_absent":2},{"student_id":"51000000-0000-0000-0000-000000000015","days_present":0,"days_absent":3}]'::jsonb) $$;
select is(pg_temp.wk() -> 'records', '[]'::jsonb, 'اللقطة تحمل أسبوع الدورة');
select is(pg_temp.push('0e000000-0000-0000-0000-000000000001', pg_temp.body('المدود', null)) || '/' || pg_temp.push('0e000000-0000-0000-0000-000000000001', pg_temp.body('المدود', null)), 'applied/duplicate', 'يصل مرة واحدة ولو أُعيد إرساله');
select is((pg_temp.wk() -> 'records' -> 0 ->> 'lessons') || '/' || (pg_temp.wk() -> 'last_surah' ->> 'surah') || '/' || (select string_agg(days_present || '-' || days_absent, ',' order by days_present) from public.weekly_attendance where circle_id = 'c1000000-0000-0000-0000-000000000001'), 'المدود/2/0-3,1-2,3-0', 'حاضر وجزئي وغائب');
select is(pg_temp.push('0e000000-0000-0000-0000-000000000002', pg_temp.body('تعديل', 99)), 'conflict', 'تعديل على نسخة قديمة يُعلَّم تعارضاً');
select * from finish();
rollback;
