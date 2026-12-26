-- spec/128 (D290): الشهري والسنوي والنطاق، وجدول الدورات على نموذج «حصر إنجازات المراكز» (AC-AR1 إلى AC-AR4 وAC-AR6)
begin;
select plan(47);
create function pg_temp.login(p int) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-00000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'سكرتير', 'sec.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم', 'teacher.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000003', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.programs (id, name, type, code) values
  ('b1000000-0000-0000-0000-000000000004', 'دورة تأهيلية للاختبار', 'course', null),
  ('b1000000-0000-0000-0000-000000000005', 'حلقة التفسير للاختبار', 'course', null);
insert into public.circles (id, center_id, name, type, program_id, active, start_date) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'حلقة قائمة', 'hifz', null, true, null),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'دورة انتهت', 'course', 'b1000000-0000-0000-0000-000000000004', true, null),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'تفسير', 'course', 'b1000000-0000-0000-0000-000000000005', true, null),
  ('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'دورة بلا طلاب', 'course', null, true, '2026-06-01'),
  ('c1000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'دورة أخرى', 'course', null, true, null);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from)
  select id, 'a0000000-0000-0000-0000-000000000004', 'main', '2026-01-01' from public.circles where id::text like 'c1000000%';
insert into public.profiles (id, full_name, username, account_kind)
  select ('b0000000-0000-0000-0000-00000000000' || n)::uuid, 'طالب ' || n, 'student.' || n, 'student' from generate_series(1, 3) n;
insert into public.students (id, profile_id, home_center_id)
  select ('d0000000-0000-0000-0000-00000000000' || n)::uuid, ('b0000000-0000-0000-0000-00000000000' || n)::uuid, 'c0000000-0000-0000-0000-00000000000a' from generate_series(1, 3) n;
insert into public.enrollments (student_id, circle_id, center_id, start_date, end_date, status) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-02-01', null, 'active'),
  ('d0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-02-01', '2026-03-10', 'ended'),
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '2026-02-10', '2026-03-25', 'ended'),
  ('d0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '2026-02-10', '2026-03-25', 'ended'),
  ('d0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '2026-02-10', null, 'active'),
  ('d0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', '2026-05-01', null, 'active'),
  ('d0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', '2026-05-01', null, 'active');
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-03-01', 'present', 'a0000000-0000-0000-0000-000000000004'),
  ('d0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-03-02', 'absent', 'a0000000-0000-0000-0000-000000000004'),
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '2026-04-01', 'present', 'a0000000-0000-0000-0000-000000000004'),
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '2026-03-03', 'present', 'a0000000-0000-0000-0000-000000000004');
update public.circles set active = false, archived_at = '2026-04-20' where id = 'c1000000-0000-0000-0000-000000000002';
insert into public.monthly_reports (circle_id, center_id, teacher_id, period) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', '2026-02-01'),
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', '2026-03-01');
insert into public.courses (id, circle_id, title) values ('d1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000002', 'دورة انتهت')
  on conflict (circle_id) do update set id = excluded.id;
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000009', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":50}', '[{"min":50,"label":"مقبول"},{"min":0,"label":"راسب"}]');
insert into public.exams (id, title, kind, template_id, template_snapshot, circle_id, center_id, course_id, examiner_id, status, exam_date, approved_by, approved_at) values
  ('ee000000-0000-0000-0000-000000000001', 'نهائي', 'course_final', 'e1000000-0000-0000-0000-000000000009', '{}', 'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a',
   'd1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'approved', '2026-04-05', 'a0000000-0000-0000-0000-000000000001', '2026-04-06');
insert into public.exam_results (exam_id, student_id, center_id, scores, total, grade, passed, entered_by) values
  ('ee000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', '{}', 88, 'جيد', true, 'a0000000-0000-0000-0000-000000000001'),
  ('ee000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', '{}', 70, 'جيد', true, 'a0000000-0000-0000-0000-000000000001'),
  ('ee000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', '{}', 20, 'راسب', false, 'a0000000-0000-0000-0000-000000000001');

insert into public.certificate_templates (id, name, kind, title, body) values ('ce000000-0000-0000-0000-000000000001', 'إتمام', 'course_completion', 'شهادة إتمام', 'نص الشهادة');
insert into public.certificates (cert_year, seq, serial, template_id, template_version, template_snapshot, student_id, center_id, related_entity_type, related_entity_id, data_snapshot, verify_code, requested_by, status)
  select 2026, n, 'T-' || n, 'ce000000-0000-0000-0000-000000000001', 1, '{}', ('d0000000-0000-0000-0000-00000000000' || n)::uuid, 'c0000000-0000-0000-0000-00000000000a',
         'course', 'd1000000-0000-0000-0000-000000000001', '{}', repeat(chr(64 + n), 26), 'a0000000-0000-0000-0000-000000000001', 'pending_signatures' from generate_series(1, 2) n;

create temp table t (k text primary key, id uuid);
grant all on t to authenticated;
create function pg_temp.g(p_k text) returns jsonb language sql as $$ select public.get_weekly_admin_report((select id from t where k = p_k)) $$;
create function pg_temp.f(p_k text, p_kind text, p_center text, p_metric text, p_field text default 'site') returns text language sql as $$
  select x ->> p_field from jsonb_array_elements(pg_temp.g(p_k) -> 'facts') x
   where x ->> 'kind' = p_kind and x ->> 'metric' = p_metric and x ->> 'center_id' = 'c0000000-0000-0000-0000-00000000000' || p_center $$;

-- نوع الدورة: بالكود أولاً ثم بالاسم
select is((select string_agg(private.course_report_type(c, n), ',') from (values ('C02', 'x'), ('C04', 'x'), ('C05', 'x'), ('C06', 'x'), ('C07', 'x'), ('C01', 'دورة إتقان سورة الفاتحة'), ('C03', 'دورة الأحكام التمهيدية'), ('C08', 'تلقين'), ('C09', 'دورة تفسير')) v (c, n)),
  'reading,qualifying,advanced,sanad_prep,sanad,other,other,other,tafsir', 'النوع بكود الكتالوج، والكود الجديد بالاسم');
select is((select string_agg(private.course_report_type(null, n), ',') from (values ('حلقة التفسير'), ('دورة تأهيل سند'), ('دورات السند الحاضر والغيبي'), ('سند برواية حفص عن عاصم'), ('حلقة القراءة العربية'), ('دورة أحكام عليا'), ('دورة الاحكام التأهيلية'), ('الراسخين'), (null)) v (n)),
  'tafsir,sanad_prep,sanad,sanad,reading,advanced,qualifying,other,other', 'وبالاسم لما لا كود له، والمجهول «أخرى»');

select pg_temp.login(4); set local role authenticated;
select throws_ok($$select public.create_weekly_admin_report('2026-03-01', 'month', 'both')$$, 'P0001', 'forbidden', 'المعلم لا يُنشئ');
reset role; select pg_temp.login(3); set local role authenticated;
select throws_ok($$select public.create_weekly_admin_report('2026-03-02', 'month', 'both')$$, 'P0001', 'validation_failed', 'الشهر يبدأ بأوله');
select throws_ok($$select public.create_weekly_admin_report('2026-03-01', 'year', 'both')$$, 'P0001', 'validation_failed', 'والسنة بيناير');
select throws_ok($$select public.create_weekly_admin_report('2026-03-01', 'week', 'both')$$, 'P0001', 'validation_failed', 'والأسبوع بالسبت');
select throws_ok($$select public.create_weekly_admin_report('2026-03-01', 'quarter', 'both')$$, 'P0001', 'validation_failed', 'دورية مجهولة');
select throws_ok($$select public.create_weekly_admin_report('2026-03-01', 'month', 'all')$$, 'P0001', 'validation_failed', 'نطاق مجهول');
select throws_ok($$select public.create_weekly_admin_report((date_trunc('month', now()) + interval '2 months')::date, 'month', 'both')$$, 'P0001', 'validation_failed', 'ولا شهر قادم');

insert into t select 'm', (public.create_weekly_admin_report('2026-03-01', 'month', 'both') ->> 'id')::uuid;
insert into t select 'mh', (public.create_weekly_admin_report('2026-03-01', 'month', 'hifz') ->> 'id')::uuid;
insert into t select 'mc', (public.create_weekly_admin_report('2026-03-01', 'month', 'course') ->> 'id')::uuid;
insert into t select 'apr', (public.create_weekly_admin_report('2026-04-01', 'month', 'course') ->> 'id')::uuid;
insert into t select 'may', (public.create_weekly_admin_report('2026-05-01', 'month', 'course') ->> 'id')::uuid;
insert into t select 'y', (public.create_weekly_admin_report('2026-01-01', 'year', 'both') ->> 'id')::uuid;
insert into t select 'w', (public.create_weekly_admin_report('2026-02-28') ->> 'id')::uuid;
insert into t select 'wc', (public.create_weekly_admin_report('2026-03-07', 'week', 'course') ->> 'id')::uuid;
insert into t select 'wh', (public.create_weekly_admin_report('2026-03-07', 'week', 'hifz') ->> 'id')::uuid;
insert into t select 'wapr', (public.create_weekly_admin_report('2026-03-28', 'week', 'both') ->> 'id')::uuid;
select is((select count(distinct id)::int from t), 10, 'تقرير مستقل لكل دورية وفترة ونطاق');
select is(public.create_weekly_admin_report('2026-03-01', 'month', 'hifz') ->> 'id', (select id::text from t where k = 'mh'), 'والمكرر يفتح الموجود');
select is((pg_temp.g('w') ->> 'period_type') || (pg_temp.g('w') ->> 'scope') || (pg_temp.g('w') ->> 'week_end'), 'weekboth2026-03-06', 'النداء القديم بلا دورية: أسبوعي وكلاهما');
select is((pg_temp.g('m') ->> 'week_end') || '/' || (pg_temp.g('y') ->> 'week_end'), '2026-03-31/2026-12-31', 'نهاية الشهر والسنة');

-- النطاق
select is((select count(*)::int from jsonb_array_elements(pg_temp.g('mh') -> 'facts') x where x ->> 'kind' <> 'hifz'), 0, 'نطاق التحفيظ بلا رقم للدورات');
select is((select count(*)::int from jsonb_array_elements(pg_temp.g('mc') -> 'facts') x where x ->> 'kind' <> 'course'), 0, 'ونطاق الدورات بلا رقم للتحفيظ');
select is((select count(*)::int from jsonb_array_elements(pg_temp.g('wc') -> 'facts') x where x ->> 'kind' <> 'course'), 0, 'وكذلك الأسبوعي');
select is((select count(distinct x ->> 'kind')::int from jsonb_array_elements(pg_temp.g('m') -> 'facts') x), 2, 'وكلاهما فيه النوعان');

-- الأرقام
select is(pg_temp.f('m', 'hifz', 'a', 'circles') || '/' || pg_temp.f('m', 'hifz', 'a', 'students'), '1/2', 'من انتهى تسجيله داخل الشهر يُعدّ');
select is(pg_temp.f('m', 'hifz', 'a', 'present') || '/' || pg_temp.f('m', 'hifz', 'a', 'marks') || '/' || pg_temp.f('m', 'hifz', 'a', 'recorded'), '1/2/1', 'حضور الشهر وحده');
select is(pg_temp.f('y', 'hifz', 'a', 'present') || '/' || pg_temp.f('y', 'hifz', 'a', 'marks'), '2/3', 'وحضور السنة كلها');
select is(pg_temp.f('m', 'hifz', 'a', 'reports_draft') || '/' || pg_temp.f('y', 'hifz', 'a', 'reports_draft'), '1/2', 'تقارير الشهر، ثم أشهر السنة');
select is(pg_temp.f('m', 'course', 'a', 'c_qualifying') || '/' || pg_temp.f('m', 'course', 'a', 'g_qualifying') || '/' || pg_temp.f('m', 'course', 'a', 'students'), '1/0/3', 'الدورة المنتهية تظهر في شهر عملها، وخريجوها في شهر الاختبار');
select is(pg_temp.f('apr', 'course', 'a', 'c_qualifying') || '/' || pg_temp.f('apr', 'course', 'a', 'g_qualifying'), '1/2', 'والخريجون هم الناجحون وحدهم');
select is(pg_temp.f('may', 'course', 'a', 'c_qualifying'), '0', 'ولا تظهر بعد أرشفتها ولو بقي تسجيل مفتوح');
select is(pg_temp.f('may', 'course', 'a', 'c_tafsir') || '/' || pg_temp.f('may', 'course', 'a', 'c_other'), '1/1', 'التفسير بنوعه، وما لا نوع له «أخرى»، والدورة بلا طلاب لا تُحسب قبل بدايتها');
select is((select sum((x ->> 'site')::int)::int from jsonb_array_elements(pg_temp.g('y') -> 'facts') x where x ->> 'metric' like 'c\_%'), 4, 'مجموع الأنواع = دورات السنة، ومنها قائمة لم يُسجَّل طلابها');
select is(pg_temp.f('m', 'hifz', 'b', 'circles') || '/' || pg_temp.f('m', 'course', 'b', 'c_reading'), '0/0', 'صف لكل مركز نشط ولو بلا عمل');
select is(pg_temp.f('m', 'course', 'a', 'circles'), null, 'عدد الدورات يُحسب من الأنواع ولا يُخزَّن');
reset role; select pg_temp.login(1); set local role authenticated;
select is((select sum((x ->> 'graduates')::int)::int from jsonb_array_elements(public.course_states()) x),
          (select sum((x ->> 'site')::int)::int from jsonb_array_elements(pg_temp.g('y') -> 'facts') x where x ->> 'metric' like 'g\_%'), 'الخريجون يطابقون course_states');
reset role; select pg_temp.login(3); set local role authenticated;

-- ما لا مصدر له
select ok((select x ? 'site' and x -> 'site' = 'null'::jsonb from jsonb_array_elements(pg_temp.g('m') -> 'facts') x where x ->> 'metric' = 'sard_events' limit 1), 'السرد بلا قيمة من الموقع: فارغ لا صفر');
select lives_ok($$select public.set_weekly_admin_facts((select id from t where k = 'm'), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"sard_events": 2, "sard_students": 15}', '{"sard_events": null, "sard_students": null}')$$, 'ويُكتب يدوياً');
select lives_ok($$select public.refresh_weekly_admin_facts((select id from t where k = 'm'), (pg_temp.g('m') ->> 'version')::int)$$, 'تحديث الأرقام');
select is(pg_temp.f('m', 'hifz', 'a', 'sard_students', 'edited'), '15', 'ولا يمحوه التحديث');
select throws_ok($$select public.set_weekly_admin_facts((select id from t where k = 'm'), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"sard_events": 3}', '{"sard_events": null}')$$, 'P0001', 'stale_version', 'من لا يرى ما كُتب لا يمحوه');
select lives_ok($$select public.set_weekly_admin_facts((select id from t where k = 'm'), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"sard_events": null}', '{"sard_events": 2}')$$, 'ويُفرَّغ');
select is(pg_temp.f('m', 'hifz', 'a', 'sard_events', 'edited'), null, 'فيعود فارغاً');

-- التناقض: «سجّلت» لا تزيد على مجموع أنواع الدورات
select throws_ok($$select public.set_weekly_admin_facts((select id from t where k = 'mc'), 'course', 'c0000000-0000-0000-0000-00000000000a', '{"recorded": 2}', '{"recorded": 1}')$$, 'P0001', 'validation_failed', 'دورات سجّلت أكثر من الدورات');
select lives_ok($$select public.set_weekly_admin_facts((select id from t where k = 'mc'), 'course', 'c0000000-0000-0000-0000-00000000000a', '{"c_reading": 1, "recorded": 2}', '{"c_reading": 0, "recorded": 1}')$$, 'وتُقبل بعد زيادة نوع');

-- الإخفاء
select lives_ok($$select public.set_weekly_admin_hidden((select id from t where k = 'mc'), (pg_temp.g('mc') ->> 'version')::int, array['course-attendance'])$$, 'إخفاء جدول حضور الدورات وحده');

-- أعمال التقارير السابقة
select public.save_weekly_admin_report(id, (pg_temp.g(k) ->> 'version')::int, null, jsonb_build_array(jsonb_build_object('title', 'عمل ' || k, 'details', '', 'status', 'done')), '[]', null) from t where k in ('w', 'wc', 'wh', 'wapr', 'mh');
create function pg_temp.src(p_k text) returns text language sql as $$ select string_agg(x ->> 'title', ',' order by i) from jsonb_array_elements(pg_temp.g(p_k) -> 'source_works') with ordinality s (x, i) $$;
select is(pg_temp.src('m'), 'عمل w,عمل wc,عمل wh', 'الشهري يعرض أعمال أسابيعه، والأسبوع لشهر نهايته');
select is(pg_temp.src('mh'), 'عمل w,عمل wh', 'ونطاق التحفيظ: أسابيعه و«كلاهما»');
select is(pg_temp.src('apr'), 'عمل wapr', 'والأسبوع بين شهرين مرة واحدة');
select is(pg_temp.src('y'), 'عمل mh', 'والسنوي من الشهري');
select is(pg_temp.src('w'), null, 'والأسبوعي بلا مصدر');
select is(pg_temp.g('y') ->> 'records_from', '2026-03-01', 'بداية السجلات في السنوي');
reset role;
select is((select count(*)::int from public.weekly_admin_reports where works @> '[{"title":"عمل mh"}]'), 1, 'والمصدر لا يتغير');

select throws_ok($$insert into public.weekly_admin_reports (period_type, week_start, week_end) values ('month', '2026-06-01', '2026-06-29')$$, '23514', null, 'القيد يمنع نهاية لا توافق الدورية');
select * from finish();
rollback;
