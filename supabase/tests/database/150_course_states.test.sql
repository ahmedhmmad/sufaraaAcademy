-- spec/116: المنتهية = اختبار نهائي معتمد + شهادات مطلوبة لكل الناجحين
begin;
select plan(16);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;
create function pg_temp.f(p_circle text, p_key text) returns text language sql as $$
  select x ->> p_key from jsonb_array_elements(public.course_states()) x where x ->> 'circle_id' = p_circle $$;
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

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(jsonb_array_length(public.course_states()), 2, 'مشرف المركز: دورات مركزه وحدها، بلا حلقات التحفيظ');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000002', 'state') || coalesce(pg_temp.f('c1000000-0000-0000-0000-000000000002', 'stage'), '-'), 'running-', 'الاختبار الجزئي لا يُحسب نهائياً');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'stage'), 'exam', 'اختبار قيد الرصد');
select pg_temp.exam_status('ee000000-0000-0000-0000-000000000001', 'scored');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'stage'), 'approval', 'بانتظار الاعتماد');
select pg_temp.exam_status('ee000000-0000-0000-0000-000000000001', 'approved');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'state') || pg_temp.f('c1000000-0000-0000-0000-000000000001', 'stage'), 'runningcertificates', 'معتمد بلا طلب شهادات: ما زالت قائمة');
select pg_temp.cert(1, '51000000-0000-0000-0000-000000000001', 'course', 'd0000000-0000-0000-0000-000000000001', 'pending_signatures');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'state') || pg_temp.f('c1000000-0000-0000-0000-000000000001', 'requested'), 'running1', 'شهادة ناجح واحد من اثنين لا تكفي');
select pg_temp.cert(2, '51000000-0000-0000-0000-000000000002', 'exam', 'ee000000-0000-0000-0000-000000000001', 'pending_center');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'state'), 'running', 'شهادة لم يعتمدها مشرف المركز لا تُحسب');
select pg_temp.cert(3, '51000000-0000-0000-0000-000000000002', 'course', 'd0000000-0000-0000-0000-000000000001', 'pending_signatures');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'state'), 'finished', 'منتهية بعد طلب شهادات كل الناجحين، والراسب لا يمنع');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'graduates') || ' ' || pg_temp.f('c1000000-0000-0000-0000-000000000001', 'exam_date'), '2 2026-06-01', 'عدد الخريجين وتاريخ الاختبار');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000003', 'state'), null, 'دورة مركز آخر لا تظهر لمشرف المركز');

reset role;
update public.circles set active = false, archived_at = now() where id in ('c1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000002');
update public.circles set active = false where id = 'c1000000-0000-0000-0000-000000000003';
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'state') || pg_temp.f('c1000000-0000-0000-0000-000000000001', 'archived'), 'finishedtrue', 'المنتهية تبقى ظاهرة بعد أرشفتها');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000002', 'state'), null, 'المؤرشفة التي لم تنتهِ لا تظهر');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000003', 'state'), 'stopped', 'الموقوفة خارج العددين، ومشرف الدورات يرى كل المراكز');
select pg_temp.exam_status('ee000000-0000-0000-0000-000000000001', 'reopened');
select is(pg_temp.f('c1000000-0000-0000-0000-000000000001', 'state'), null, 'إعادة فتح الاختبار تُخرجها من المنتهية');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000011');
set local role authenticated;
select is(jsonb_array_length(public.course_states()), 0, 'الطالب غير المسجَّل لا يرى شيئاً');
reset role;
set local role anon;
select throws_ok($$select public.course_states()$$, '42501', null, 'الزائر مرفوض');
reset role;
select * from finish();
rollback;
