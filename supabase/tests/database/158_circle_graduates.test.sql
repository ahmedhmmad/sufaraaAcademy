-- spec/123 (D285): الدورة المنتهية وخريجوها، ومن خرج من الحلقة، ومن يرى أسماءهم
begin;
select plan(17);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;
create function pg_temp.g(p_circle text, p_student text, p_key text) returns text language sql as $$
  select x ->> p_key from jsonb_array_elements(public.circle_graduates(p_circle::uuid) -> 'rows') x where x ->> 'student_id' = p_student $$;
create function pg_temp.n(p_circle text) returns int language sql as $$
  select jsonb_array_length(public.circle_graduates(p_circle::uuid) -> 'rows') $$;
create function pg_temp.cert(p_n int, p_student uuid, p_type text, p_rel uuid, p_status text) returns void language sql security definer as $$
  insert into public.certificates (cert_year, seq, serial, template_id, template_version, template_snapshot, student_id, center_id,
    related_entity_type, related_entity_id, data_snapshot, verify_code, requested_by, status)
  values (2026, p_n, 'T-' || p_n, 'ce000000-0000-0000-0000-000000000001', 1, '{}', p_student, 'c0000000-0000-0000-0000-00000000000a',
    p_type, p_rel, '{}', repeat(chr(64 + p_n), 26), 'a0000000-0000-0000-0000-000000000001', p_status) $$;
create function pg_temp.exam_status(p uuid, p_status text) returns void language sql security definer as $$
  update public.exams set status = p_status, approved_by = case when p_status = 'approved' then 'a0000000-0000-0000-0000-000000000002'::uuid end,
         approved_at = case when p_status = 'approved' then now() end where id = p $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف الدورات', 'courses.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.a', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.b', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب 3', 'student.c', 'student');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000004', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة 1', 'course'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'دورة بلا اختبار', 'course'),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000b', 'دورة مركز ب', 'course'),
  ('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'تحفيظ', 'hifz');
insert into public.courses (id, circle_id, title) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'دورة 1')
  on conflict (circle_id) do update set id = excluded.id;
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000009', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":50}',
   '[{"min":50,"label":"مقبول"},{"min":0,"label":"راسب"}]');
insert into public.certificate_templates (id, name, kind, title, body) values
  ('ce000000-0000-0000-0000-000000000001', 'إتمام', 'course_completion', 'شهادة إتمام', 'نص الشهادة');
insert into public.exams (id, title, kind, template_id, template_snapshot, circle_id, center_id, course_id, examiner_id, status, scheduled_at) values
  ('ee000000-0000-0000-0000-000000000001', 'نهائي', 'course_final', 'e1000000-0000-0000-0000-000000000009', '{}',
   'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'd0000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000001', 'scoring', '2026-06-01'),
  ('ee000000-0000-0000-0000-000000000002', 'جزئي', 'course_test', 'e1000000-0000-0000-0000-000000000009', '{}',
   'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', null,
   'a0000000-0000-0000-0000-000000000001', 'scoring', null);
insert into public.exam_results (exam_id, student_id, center_id, scores, total, grade, passed, entered_by) values
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '{}', 88, 'جيد', true, 'a0000000-0000-0000-0000-000000000001'),
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '{}', 70, 'جيد', true, 'a0000000-0000-0000-0000-000000000001'),
  ('ee000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', '{}', 20, 'راسب', false, 'a0000000-0000-0000-0000-000000000001');

insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000005', 'معلم الدورة', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000007', 'معلم آخر', 'teacher.b', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'teacher'), ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000005', 'main', '2026-01-01');
-- 1 ناجح انتهى تسجيله، 2 ناجح ما زال مسجَّلاً، 3 راسب ما زال مسجَّلاً. وفي التحفيظ: 1 نُقل، 2 انتهى، 3 خرج ثم عاد
insert into public.enrollments (student_id, circle_id, center_id, start_date, end_date, status) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-01-01', '2026-06-01', 'ended'),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-01-01', null, 'active'),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-01-01', null, 'active'),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', '2026-01-01', '2026-02-01', 'transferred'),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', '2026-01-01', '2026-03-01', 'ended'),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', '2026-01-01', '2026-02-01', 'ended'),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', '2026-03-01', null, 'active');

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'outcome'), 'ended', 'قبل اعتماد الاختبار: انتهى تسجيله وليس ناجحاً');
select pg_temp.exam_status('ee000000-0000-0000-0000-000000000001', 'approved');
select pg_temp.cert(1, '51000000-0000-0000-0000-000000000001', 'course', 'd0000000-0000-0000-0000-000000000001', 'pending_signatures');
select is(public.circle_graduates('c1000000-0000-0000-0000-000000000001') -> 'state' ->> 'state', 'running', 'شهادة ناجح لم تُطلب: ما زالت قائمة');
select pg_temp.cert(2, '51000000-0000-0000-0000-000000000002', 'exam', 'ee000000-0000-0000-0000-000000000001', 'rendering');
select is(public.circle_graduates('c1000000-0000-0000-0000-000000000001') -> 'state' ->> 'state', 'finished', 'الحالة من course_states نفسها');
select is(pg_temp.n('c1000000-0000-0000-0000-000000000001'), 2, 'الناجحان في القسم، والراسب المسجَّل ليس فيه');
select is(pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'outcome') || ' ' || pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'mark') || ' ' || pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'grade') || ' ' || pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'exam_date'), 'passed 88.00 جيد 2026-06-01', 'الدرجة والتقدير وتاريخ الاختبار');
select is(pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'certificate') || ' ' || pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002', 'certificate'), 'pending_signatures rendering', 'حالة شهادة الدورة وشهادة الاختبار');
select is(pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'enrolled') || pg_temp.g('c1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002', 'enrolled'), 'falsetrue', 'الناجح الذي ما زال مسجَّلاً بعلامته');
select is(public.circle_graduates('c1000000-0000-0000-0000-000000000004') ->> 'state', null, 'حلقة التحفيظ بلا حالة دورة');
select is(pg_temp.g('c1000000-0000-0000-0000-000000000004', '51000000-0000-0000-0000-000000000001', 'outcome') || ' ' || pg_temp.g('c1000000-0000-0000-0000-000000000004', '51000000-0000-0000-0000-000000000002', 'outcome'), 'transferred ended', 'المنقول ومن انتهى تسجيله');
select is(pg_temp.g('c1000000-0000-0000-0000-000000000004', '51000000-0000-0000-0000-000000000003', 'outcome'), null, 'من عاد إلى الحلقة ليس بين من خرج');

select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(pg_temp.n('c1000000-0000-0000-0000-000000000001'), 2, 'معلم الدورة يرى خريجيها بعد انتهاء تسجيلهم');
select is(pg_temp.n('c1000000-0000-0000-0000-000000000004'), 0, 'ولا يرى من خرج من حلقة غيره');
select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(pg_temp.n('c1000000-0000-0000-0000-000000000001'), 0, 'معلم آخر في المركز لا يرى خريجي الدورة');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is(pg_temp.n('c1000000-0000-0000-0000-000000000001'), 0, 'مشرف مركز آخر لا يرى شيئاً');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(pg_temp.n('c1000000-0000-0000-0000-000000000001'), 2, 'مشرف الدورات يرى كل المراكز');
select pg_temp.login('a0000000-0000-0000-0000-000000000012');
select is(pg_temp.n('c1000000-0000-0000-0000-000000000001'), 0, 'الطالب المسجَّل لا يرى أسماء غيره');
reset role;
set local role anon;
select throws_ok($$select public.circle_graduates('c1000000-0000-0000-0000-000000000001')$$, '42501', null, 'الزائر مرفوض');
reset role;
select * from finish();
rollback;
