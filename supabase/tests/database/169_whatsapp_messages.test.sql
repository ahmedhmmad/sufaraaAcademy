-- spec/131: رسائل الواتساب في الأرشيف (AC-WM1 إلى AC-WM9)
begin;
select plan(78);

create function pg_temp.u(n int) returns uuid language sql as $$ select ('a0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.c(n int) returns uuid language sql as $$ select ('c1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.s(n int) returns uuid language sql as $$ select ('53000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.op(n int) returns uuid language sql as $$ select ('0b000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.login(n int) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', pg_temp.u(n), 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
declare d text; m text; begin execute p; return 'ok';
exception when others then get stacked diagnostics d = pg_exception_detail, m = message_text;
  return m || '|' || coalesce(nullif(d, '')::jsonb ->> 'reason', nullif(d, '')::jsonb ->> 'permission', ''); end $$;
create function pg_temp.t(n int) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.wa_unrecorded(7) -> 'teachers') x where x ->> 'user_id' = pg_temp.u(n)::text $$;
create function pg_temp.msg(p_op int, p_name text) returns public.wa_messages language sql security definer as $$
  select m from public.wa_messages m where m.campaign_id = pg_temp.op(p_op) and m.name = p_name $$;
create function pg_temp.svc(p text) returns void language plpgsql security definer as $$ begin execute p; end $$;
create function pg_temp.att(p_student int, p_circle int, d date) returns void language sql security definer as $$
  insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select pg_temp.s(p_student), ci.id, ci.center_id, d, 'present', pg_temp.u(3) from public.circles ci where ci.id = pg_temp.c(p_circle) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'), ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone, must_change_password) values
  (pg_temp.u(1), 'مدير', 'admin.one', 'staff', '+970590000001', false),
  (pg_temp.u(2), 'مشرف أ', 'sup.a', 'staff', '+970590000002', false),
  (pg_temp.u(3), 'معلم مقصر', 'teacher.a', 'staff', '+970590000003', false),
  (pg_temp.u(4), 'معلم ملتزم', 'teacher.b', 'staff', '+970590000004', false),
  (pg_temp.u(5), 'معلم جديد', 'teacher.c', 'staff', '+970590000005', false),
  (pg_temp.u(6), 'معلم بلا رقم', 'teacher.d', 'staff', null, false),
  (pg_temp.u(7), 'معلم منته', 'teacher.e', 'staff', '+970590000007', false),
  (pg_temp.u(8), 'معلم ب', 'teacher.f', 'staff', '+970590000008', false),
  (pg_temp.u(9), 'معلم بلا جدول', 'teacher.g', 'staff', '+970590000009', false);
insert into public.user_global_roles (user_id, role) values (pg_temp.u(1), 'admin');
insert into public.center_memberships (user_id, center_id, role) values (pg_temp.u(2), 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.center_memberships (user_id, center_id, role)
select pg_temp.u(n), 'c0000000-0000-0000-0000-00000000000a', 'teacher' from unnest(array[3, 4, 5, 6, 7, 9]) n;
insert into public.center_memberships (user_id, center_id, role) values (pg_temp.u(8), 'c0000000-0000-0000-0000-00000000000b', 'teacher');

-- 1 و2 للمقصر (يومية وأسبوعية) | 3 للملتزم | 4 للجديد | 5 لمن بلا رقم | 6 دورة منتهية | 7 في مركز ب | 8 بلا معلم | 9 بلا جدول | 10 بلا طلاب
insert into public.circles (id, center_id, name, type, gender, programs)
select pg_temp.c(n), case when n = 7 then 'c0000000-0000-0000-0000-00000000000b' else 'c0000000-0000-0000-0000-00000000000a' end::uuid,
       'اسم ' || n, case when n in (2, 6) then 'course' else 'hifz' end, 'mixed', case when n in (2, 6) then '{}'::text[] else array['hifz'] end
  from generate_series(1, 10) n;
update public.circles set recording_mode = 'daily' where id = any (array(select pg_temp.c(n) from generate_series(1, 10) n));
update public.circles set recording_mode = 'weekly', recording_mode_since = current_date - 10 where id in (pg_temp.c(2), pg_temp.c(6));
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  (pg_temp.c(1), pg_temp.u(3), 'main', current_date - 90), (pg_temp.c(2), pg_temp.u(3), 'main', current_date - 90),
  (pg_temp.c(3), pg_temp.u(4), 'main', current_date - 90), (pg_temp.c(4), pg_temp.u(5), 'main', current_date - 2),
  (pg_temp.c(5), pg_temp.u(6), 'main', current_date - 90), (pg_temp.c(6), pg_temp.u(7), 'main', current_date - 90),
  (pg_temp.c(7), pg_temp.u(8), 'main', current_date - 90), (pg_temp.c(9), pg_temp.u(9), 'main', current_date - 90),
  (pg_temp.c(10), pg_temp.u(4), 'main', current_date - 90);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
select pg_temp.c(n), w, current_date - 60 from unnest(array[1, 3, 4, 5, 7, 8, 10]) n, generate_series(1, 7) w;
insert into public.profiles (id, full_name, username, account_kind)
select ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'طالب ' || n, 'st.' || n, 'student' from generate_series(1, 9) n;
insert into public.students (id, profile_id, home_center_id)
select pg_temp.s(n), ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, case when n = 7 then 'c0000000-0000-0000-0000-00000000000b' else 'c0000000-0000-0000-0000-00000000000a' end::uuid from generate_series(1, 9) n;
insert into public.enrollments (student_id, circle_id, program, start_date)
select pg_temp.s(n), pg_temp.c(n), 'hifz', current_date - 30 from generate_series(1, 9) n;
insert into public.circle_cancellations (circle_id, work_date, reason) values (pg_temp.c(1), current_date - 3, 'ظرف');
-- رصد: المقصر 4 أيام من 7 (وواحد ملغى)، والملتزم كلها
select pg_temp.att(1, 1, current_date - d) from unnest(array[4, 5, 6, 7]) d;
select pg_temp.att(3, 3, current_date - d) from generate_series(1, 7) d;
-- الدورة 6 منتهية: نهائيها معتمد وشهادة ناجحها مطلوبة
insert into public.courses (id, circle_id, title, pass_mark) values ('d0000000-0000-0000-0000-000000000006', pg_temp.c(6), 'منتهية', 60)
  on conflict (circle_id) do update set id = excluded.id;
insert into public.evaluation_templates (id, name, kind, version, criteria, grade_bands) values
  ('e1000000-0000-0000-0000-000000000009', 'نهائي دورة', 'course_final', 1,
   '{"items":[{"key":"t","label":"الدرجة","weight":100,"max":100}],"penalties":{"mistake":0,"hesitation":0},"pass_mark":60}',
   '[{"min":90,"label":"ممتاز"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]');

set local role authenticated;
select throws_ok('select 1 from public.wa_messages', '42501', null, 'الرسائل لا تُقرأ من المتصفح مباشرة');
select throws_ok('select 1 from public.wa_templates', '42501', null, 'ولا القوالب');
select throws_ok($$select public.admin_wa_open_batches()$$, '42501', null, 'ولا دوال الخدمة');

-- ------------------------------------------------ الصلاحية (AC-WM7)
select pg_temp.login(3);
select is(pg_temp.err('select public.wa_unrecorded(7)'), 'forbidden|whatsapp.send', 'المعلم لا يرى القائمة');
select is(pg_temp.err('select public.wa_archive()'), 'forbidden|whatsapp.send', 'ولا الأرشيف');
select is(pg_temp.err('select public.wa_staff_options()'), 'forbidden|whatsapp.send', 'ولا العاملين');
select is(pg_temp.err(format('select public.wa_send(%L, %L, %L, array[%L]::uuid[], null, %L)', pg_temp.op(90), 'عنوان', 'staff', pg_temp.u(4), 'نص')), 'forbidden|whatsapp.send', 'ولا يرسل');

-- ------------------------------------------------ من لم يرصد (AC-WM1, AC-WM2)
select pg_temp.login(1);
select ok(pg_temp.t(3) ->> 'details' like '%حلقة اسم 1: حصتان لم تُرصد%', 'المقصر: أمس وقبله، لا الملغى ولا اليوم');
select ok(pg_temp.t(3) ->> 'details' like '%دورة اسم 2: تأخر رصد الأسبوع 3 أيام%', 'والأسبوعية بأيام تأخرها');
select is(pg_temp.t(4), null, 'الملتزم لا يظهر، وحلقته بلا طلاب لا تُحسب');
select ok(pg_temp.t(5) ->> 'details' like '%حصتان%', 'المعلم الجديد: من تولّيه فقط');
select is((pg_temp.t(6) ->> 'has_phone')::boolean, false, 'من بلا رقم معلَّم');
select is(pg_temp.t(3) ->> 'state', 'never', 'لا دخول له ولا عمل قط: لم يدخل، ولو كان رصد بعض الأيام مسجَّلاً باسم غيره');
select is(pg_temp.t(9) ->> 'state', 'never', 'ومن لم يدخل قط يظهر ولو كانت حلقته بلا جدول');
select pg_temp.svc($$insert into auth.users (id, last_sign_in_at) select pg_temp.u(n), now() - interval '40 days' from unnest(array[3, 5, 6, 7, 9]) n
  on conflict (id) do update set last_sign_in_at = excluded.last_sign_in_at$$);
select is(left(pg_temp.t(3) ->> 'last_seen', 10), left(to_jsonb(now() - interval '40 days') #>> '{}', 10), 'آخر دخول له');
select is(pg_temp.t(3) ->> 'state', 'partial', 'رصد بعض الحصص وترك بعضها');
select ok(pg_temp.t(3) ->> 'details' like '%حصتان لم تُرصد من أصل 6 (%' || to_char(current_date - 2, 'DD/MM') || '، %' || to_char(current_date - 1, 'DD/MM') || ')%', 'وأيامه الفائتة بتواريخها');
select ok(pg_temp.t(3) ->> 'details' like '%ولم يُرصد أي أسبوع بعد%', 'والأسبوعية التي لم تُرصد قط');
select is(pg_temp.t(6) ->> 'state', 'none', 'دخل ولم يرصد شيئاً');
select is(pg_temp.t(6) ->> 'details', 'حلقة اسم 5: 7 حصص لم تُرصد، وهي كل حصص الفترة', 'وبيانه بلا سرد أيامه كلها');
select is(pg_temp.t(7) ->> 'state', 'weekly', 'تسجيله أسبوعي ومتأخر');
select is(pg_temp.t(9) ->> 'state', 'no_schedule', 'دخل ولم يرصد وحلقته بلا جدول: لا يُحسب عليه حصص');
select ok(pg_temp.t(9) ->> 'details' like '%ولا أيام لها في الجدول%', 'وبيانه يقول ذلك');
-- حلقته الثانية المرصودة كاملة لا تظهر في بيانه، لكنها تنقله من «لم يرصد شيئاً»
select pg_temp.svc($$insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values (pg_temp.c(8), pg_temp.u(6), 'main', current_date - 90)$$);
select pg_temp.att(8, 8, current_date - d) from generate_series(1, 7) d;
select is(pg_temp.t(6) ->> 'state', 'partial', 'رصد حلقة كاملة وترك الأخرى: رصد بعضاً');
select ok(pg_temp.t(6) ->> 'details' not like '%اسم 8%', 'ولا تُذكر حلقته المرصودة');
select pg_temp.svc($$delete from public.student_attendance where circle_id = pg_temp.c(8)$$);
select pg_temp.svc($$delete from public.circle_teachers where circle_id = pg_temp.c(8)$$);
select throws_ok('select private.wa_missed_teachers(7)', '42501', null, 'والدوال الداخلية مغلقة على المتصفح');
select is((select jsonb_agg(x) from jsonb_array_elements_text(public.wa_unrecorded(7) -> 'no_teacher') x), '["حلقة اسم 8 (مركز أ)"]'::jsonb, 'حلقة بلا معلم في التنبيه');
-- لا يُتهم معلم قبل موعده: نظام يومي بدأ أمس، ودورة أول طلابها اليوم، ونظام أسبوعي لم يمض عليه أسبوع
select pg_temp.svc($$update public.circles set recording_mode_since = current_date - 1 where id = pg_temp.c(1)$$);
select ok(pg_temp.t(3) ->> 'details' like '%حلقة اسم 1: حصة واحدة لم تُرصد%', 'ما قبل التحويل إلى اليومي لا يُحسب حصصاً فائتة');
select pg_temp.svc($$update public.circles set recording_mode_since = null where id = pg_temp.c(1)$$);
select pg_temp.svc($$update public.enrollments set start_date = current_date where circle_id = pg_temp.c(2)$$);
select ok(pg_temp.t(3) ->> 'details' not like '%دورة اسم 2%', 'دورة انضم أول طلابها اليوم ليست متأخرة');
select pg_temp.svc($$update public.enrollments set start_date = current_date - 30 where circle_id = pg_temp.c(2)$$);
select pg_temp.svc($$update public.circles set recording_mode_since = current_date - 7 where id = pg_temp.c(2)$$);
select ok(pg_temp.t(3) ->> 'details' not like '%دورة اسم 2%', 'ويوم الموعد الأول نفسه ليس تأخراً');
select pg_temp.svc($$update public.circles set recording_mode_since = current_date - 10 where id = pg_temp.c(2)$$);
select is(pg_temp.err('select public.wa_unrecorded(5)'), 'validation_failed|', 'فترة غير معروفة');
select is(
  (select jsonb_array_length(jsonb_path_query_array(c -> 'days', '$[*] ? (@.no_session == false && @.enrolled > 0 && @.recorded == 0)'))
     from jsonb_array_elements(public.circle_recording_report(current_date - 7, current_date - 1) -> 'circles') c where c ->> 'circle_id' = pg_temp.c(1)::text),
  2, 'والعدد يطابق «متابعة التسجيل»');

-- الدورة المنتهية
select isnt(pg_temp.t(7), null, 'الدورة 6 قبل انتهائها تظهر');
reset role;
-- تجهيز نتيجة جاهزة (لا مسار الرصد، وهو مختبَر في ملفاته)
set local session_replication_role = replica;
insert into public.exams (id, title, kind, center_id, circle_id, course_id, template_id, template_snapshot, status, exam_date, approved_at, approved_by, scheduled_at, examiner_id)
select 'ea000000-0000-0000-0000-000000000001', 'نهائي', 'course_final', 'c0000000-0000-0000-0000-00000000000a', pg_temp.c(6), 'd0000000-0000-0000-0000-000000000006', t.id,
       jsonb_build_object('criteria', t.criteria, 'grade_bands', t.grade_bands), 'approved', current_date - 1, now(), pg_temp.u(2), now(), pg_temp.u(1)
  from public.evaluation_templates t where t.id = 'e1000000-0000-0000-0000-000000000009';
insert into public.exam_results (exam_id, student_id, center_id, scores, total, grade, passed, entered_by)
values ('ea000000-0000-0000-0000-000000000001', pg_temp.s(6), 'c0000000-0000-0000-0000-00000000000a', '{"t": 95}', 95, 'ممتاز', true, pg_temp.u(1));
insert into public.certificate_templates (id, name, kind, title, body, active) values ('ce000000-0000-0000-0000-000000000001', 'شهادة دورة', 'course_completion', 'شهادة', '{student}', true);
insert into public.certificates (cert_year, seq, serial, template_id, template_version, template_snapshot, student_id, center_id, related_entity_type, related_entity_id, data_snapshot, verify_code, requested_by)
values (2026, 1, 'T-1', 'ce000000-0000-0000-0000-000000000001', 1, '{"kind":"course_completion"}', pg_temp.s(6), 'c0000000-0000-0000-0000-00000000000a', 'course',
        'd0000000-0000-0000-0000-000000000006', '{}', repeat('A', 26), pg_temp.u(1));
set local session_replication_role = origin;
create temp table fin as select private.finished_course_ids() as id; grant select on fin to authenticated;
set local role authenticated;
select is(pg_temp.t(7), null, 'وبعد انتهائها لا يُذكَّر معلمها');
select is((select array_agg(id) from fin),
  (select array_agg((x ->> 'circle_id')::uuid) from jsonb_array_elements(public.course_states()) x where x ->> 'state' = 'finished'), 'والمنتهية هنا هي المنتهية في صفحة الدورات');

-- ------------------------------------------------ النص والمعاينة والإرسال (AC-WM3, 4, 8)
select is(pg_temp.err($$select public.wa_preview('staff', array[pg_temp.u(4)], null, 'مرحباً {شيء}')$$), 'validation_failed|wa_unknown_field', 'خانة غير معروفة');
select is(pg_temp.err($$select public.wa_preview('staff', array[pg_temp.u(4)], null, 'مرحباً {التفاصيل}')$$), 'validation_failed|wa_unknown_field', 'وخانة لا تصلح للعاملين');
select is(pg_temp.err($$select public.wa_preview('staff', array[pg_temp.u(4)], null, 'اجتماع يوم …')$$), 'validation_failed|wa_incomplete_text', 'نص ناقص');
create temp table pv as select public.wa_preview('unrecorded', array[pg_temp.u(3), pg_temp.u(4), pg_temp.u(6)], null, (select t ->> 'body' from jsonb_array_elements(public.wa_templates_list()) t where t ->> 'code' = 'recording_reminder')) as j;
select is((select (j ->> 'count')::int from pv), 1, 'من رصد يسقط من الإرسال ولو اختير');
select is((select j -> 'no_phone' from pv), '["معلم بلا رقم"]'::jsonb, 'ومن بلا رقم يُذكر باسمه');
select ok((select j ->> 'sample' from pv) !~ '[{}…]', 'لا خانة باقية في النص');
select is((public.wa_send(pg_temp.op(1), 'تذكير بالرصد', 'unrecorded', array[pg_temp.u(3), pg_temp.u(4), pg_temp.u(6)], null,
  (select t ->> 'body' from jsonb_array_elements(public.wa_templates_list()) t where t ->> 'code' = 'recording_reminder')) ->> 'duplicate')::boolean, false, 'أُرسلت');
select is((pg_temp.msg(1, 'معلم مقصر')).body, (select j ->> 'sample' from pv), 'المرسل هو نص المعاينة حرفياً');
select ok((pg_temp.msg(1, 'معلم مقصر')).body like '%حلقة اسم 1%' and (pg_temp.msg(1, 'معلم مقصر')).body like '%دورة اسم 2%', 'رسالة واحدة بحلقتيه');
select is((pg_temp.msg(1, 'معلم بلا رقم')).status, 'nophone', 'من بلا رقم يُسجَّل بلا رقم');
select is(public.wa_send(pg_temp.op(1), 'تذكير بالرصد', 'unrecorded', array[pg_temp.u(3)], null, 'نص آخر') - 'campaign', '{"duplicate": true, "messages": []}'::jsonb, 'والضغطة الثانية لا ترسل');
select isnt(pg_temp.t(3) ->> 'reminded_at', null, 'ويظهر أنه ذُكِّر');
select is(pg_temp.err(format('select public.wa_send(%L, %L, %L, array[%L]::uuid[], null, %L)', pg_temp.op(2), 'تذكير', 'unrecorded', pg_temp.u(4), 'نص')), 'invalid_state|whatsapp_no_recipients', 'لا مستلمين: لا يُحفظ شيء');

-- ------------------------------------------------ نتائج الخدمة (AC-WM5)
select pg_temp.svc(format('select private.wa_result(%L, null, %L, true)', (pg_temp.msg(1, 'معلم مقصر')).batch, 'انتهت المهلة'));
select is((pg_temp.msg(1, 'معلم مقصر')).status, 'unconfirmed', 'انتهاء المهلة: غير مؤكدة');
select is(jsonb_array_length(public.wa_retry(array[(pg_temp.msg(1, 'معلم مقصر')).id]) -> 'messages'), 0, 'ولا تُعاد قبل حسمها');
select is(pg_temp.err(format('select public.wa_mark_opened(%L)', (pg_temp.msg(1, 'معلم مقصر')).id)), 'not_found|', 'ولا تُفتح يدوياً');
select pg_temp.svc(format('select private.wa_missing(%L)', (pg_temp.msg(1, 'معلم مقصر')).batch));
select is((pg_temp.msg(1, 'معلم مقصر')).status, 'unconfirmed', 'قبل 3 دقائق قد تكون الخدمة ما زالت تستلمها: لا تُحسم');
select pg_temp.svc($$update public.wa_messages set claimed_at = now() - interval '4 minutes' where claimed_at is not null$$);
select pg_temp.svc(format('select private.wa_missing(%L)', (pg_temp.msg(1, 'معلم مقصر')).batch));
select is((pg_temp.msg(1, 'معلم مقصر')).status, 'failed', 'لم تعرفها الخدمة: فشلت');
select is(jsonb_array_length(public.wa_retry(array[(pg_temp.msg(1, 'معلم مقصر')).id, (pg_temp.msg(1, 'معلم بلا رقم')).id]) -> 'messages'), 1, 'فتُعاد، ومن بلا رقم يبقى');
select pg_temp.svc(format('select private.wa_result(%L, null, null, false)', (pg_temp.msg(1, 'معلم مقصر')).batch));
select pg_temp.svc(format('select private.wa_sync(%L, %L)', (pg_temp.msg(1, 'معلم مقصر')).batch,
  jsonb_build_array(jsonb_build_object('externalId', (pg_temp.msg(1, 'معلم مقصر')).id, 'status', 'delivered', 'deliveredAt', now()))));
select is((pg_temp.msg(1, 'معلم مقصر')).status, 'delivered', 'ثم وصلت');

-- ------------------------------------------------ أولياء الأمور (AC-WM9)
select pg_temp.svc($$insert into public.student_details (student_id, guardian_phone, whatsapp) values
  (pg_temp.s(1), '+970590000051', null), (pg_temp.s(3), '+970590000051', null), (pg_temp.s(4), null, '+970590000054'), (pg_temp.s(5), '+970590000055', null)$$);
select pg_temp.svc($$insert into public.consents (subject_id, type, version, given_by, given_at, withdrawn_at) values ('a1000000-0000-0000-0000-000000000005', 'messaging', 'v1', pg_temp.u(1), now(), now())$$);
create temp table gv as select public.wa_preview('guardians', null, array[pg_temp.s(1), pg_temp.s(3), pg_temp.s(4), pg_temp.s(5), pg_temp.s(9)], 'ولي أمر {الاسم} في {الحلقة}') as j;
select is((select j - 'sample' - 'sample_name' - 'names' from gv), '{"count": 2, "no_phone": ["طالب 9"], "own_phone": ["طالب 4"], "opted_out": 1}'::jsonb, 'الإخوة رسالة، ومن سحب الموافقة لا تصله');
select is((select j ->> 'sample' from gv), 'ولي أمر طالب 1 وطالب 3 في حلقة اسم 1 وحلقة اسم 3', 'باسميهما وحلقتيهما');
select is(public.wa_send(pg_temp.op(3), 'إعلان', 'guardians', null, array[pg_temp.s(1), pg_temp.s(3)], 'ولي أمر {الاسم}') ->> 'no_phone', '0', 'أُرسلت لولي الأمر');
select pg_temp.svc($$select private.erase_student(pg_temp.s(1))$$);
select is((select row((m).name, (m).phone, (m).body like '%طالب 1%')::text from (select pg_temp.msg(3, 'طالب محذوف') as m) x), '("طالب محذوف",,f)', 'والحذف النهائي يمحو الاسم والرقم والنص');

select pg_temp.svc($$update public.wa_messages set status = 'failed' where name = 'طالب محذوف'$$);
select is(jsonb_array_length(public.wa_retry(array[(pg_temp.msg(3, 'طالب محذوف')).id]) -> 'messages'), 0, 'ولا يُعاد إرسال نص محذوف إلى ولي أمر الأخ');
select is((select (x ->> 'retry')::boolean from jsonb_array_elements(public.wa_archive(30, 'failed') -> 'items') x where x ->> 'name' = 'طالب محذوف'), false, 'ولا يُعرض زر إعادتها');
select pg_temp.svc($$update public.wa_messages set status = 'pending' where name = 'طالب محذوف'$$);

-- ------------------------------------------------ نطاق المركز
select pg_temp.svc($$insert into public.role_permission_overrides (role, permission, mode, scope, updated_by) values ('center_supervisor', 'whatsapp.send', 'grant', 'center', pg_temp.u(1))$$);
select pg_temp.login(2);
select ok(pg_temp.t(3) is not null and pg_temp.t(8) is null, 'مشرف المركز يرى معلمي مركزه وحدهم');
select is(pg_temp.err(format('select public.wa_send(%L, %L, %L, array[%L]::uuid[], null, %L)', pg_temp.op(4), 'عنوان', 'staff', pg_temp.u(8), 'نص')), 'forbidden|whatsapp.send', 'ولا يرسل لغيرهم');
select is(pg_temp.err(format('select public.wa_preview(%L, null, array[%L]::uuid[], %L)', 'guardians', pg_temp.s(7), 'نص')), 'forbidden|whatsapp.send', 'ولا لطلاب غيره');
select is((public.wa_archive() -> 'counts' ->> 'all')::int, 0, 'ولا يرى ما أرسله غيره');
select is(pg_temp.err($$select public.wa_save_template(null, 'قالب', 'نص')$$), 'forbidden|whatsapp.send', 'ولا يعدّل القوالب');

-- ------------------------------------------------ الأرشيف (AC-WM6)
select pg_temp.svc($$insert into public.staff_wa_queue (user_id, kind, title, body, status, message_id, sent_at) values
  (pg_temp.u(2), 'exam_scored', 'نتائج', 'أ', 'sent', pg_temp.op(50), now()), (pg_temp.u(2), 'exam_scored', 'نتائج', 'ب', 'sent', pg_temp.op(50), now()), (pg_temp.u(2), 'exam_scored', 'فات', 'ج', 'cancelled', null, null)$$);
select pg_temp.login(1);
select is(public.wa_archive() -> 'counts', '{"all": 4, "sent": 2, "waiting": 1, "failed": 1, "opened": 0}'::jsonb, 'الأعداد: المجمّعة رسالة واحدة، والملغاة خارجها');
select is((select count(*)::int from jsonb_array_elements(public.wa_archive(30, 'cancelled') -> 'items')), 1, 'والملغاة بتصفيتها');
select is((public.wa_archive(30, null, null, 'مقصر') ->> 'total')::int, 1, 'والبحث بالاسم');

-- ------------------------------------------------ القوالب
select is(pg_temp.err(format('select public.wa_delete_template(%L)', (select t ->> 'id' from jsonb_array_elements(public.wa_templates_list()) t where t ->> 'code' = 'recording_reminder'))), 'not_found|', 'قالب الرصد لا يُحذف');
select lives_ok($$select public.wa_delete_template(public.wa_save_template(null, 'قالب جديد', 'اجتماع يوم …'))$$, 'والقالب يُضاف ويُحذف');

-- ------------------------------------------------ طلب التوقيع والكتب وخصوصيتها
select pg_temp.svc($$insert into public.letters (id, kind, title, created_by) values (pg_temp.op(70), 'letter', 'كتاب تجربة', pg_temp.u(1))$$);
select pg_temp.svc($$select private.wa_log_sign(pg_temp.op(70), pg_temp.u(1), 'S-batch-1', jsonb_build_array(jsonb_build_object('user_id', pg_temp.u(4), 'name', 'معلم ملتزم', 'phone', '+970590000004', 'text', 'وقّع')))$$);
select is((select x ->> 'title' from jsonb_array_elements(public.wa_archive(30, null, 'letters') -> 'items') x), 'طلب توقيع: كتاب تجربة', 'طلب التوقيع في الأرشيف');
select is((select (x ->> 'retry')::boolean from jsonb_array_elements(public.wa_archive(30, null, 'letters') -> 'items') x), false, 'ولا يُعاد من هنا');
select pg_temp.svc($$insert into public.role_permission_overrides (role, permission, mode, scope, updated_by) values ('accountant', 'whatsapp.send', 'grant', 'global', pg_temp.u(1))$$);
select pg_temp.svc($$insert into public.user_global_roles (user_id, role) values (pg_temp.u(8), 'accountant')$$);
select pg_temp.login(8);
select is((public.wa_archive(30, null, 'letters') ->> 'total')::int, 0, 'من مُنح الصلاحية ولا يدير الكتاب لا يرى رسائله');
select ok((public.wa_archive() ->> 'total')::int > 0, 'ويرى بقية الأرشيف');

-- ------------------------------------------------ أكثر من 500 مستلم، ورسالة لم تقبلها الخدمة
select pg_temp.login(1);
select pg_temp.svc($$insert into public.profiles (id, full_name, username, account_kind, phone)
  select pg_temp.u(1000 + n), 'موظف ' || n, 'emp.' || n, 'staff', '+9705988' || lpad(n::text, 5, '0') from generate_series(1, 501) n$$);
select is((select array_agg(n order by n) from (select count(*)::int as n from jsonb_array_elements(
    public.wa_send(pg_temp.op(5), 'للجميع', 'staff', array(select pg_temp.u(1000 + n) from generate_series(1, 501) n), null, 'مرحباً {الاسم}') -> 'messages') m group by m ->> 'batch') x),
  array[1, 500], 'الدفعة لا تزيد على 500');
select pg_temp.svc(format('select private.wa_sync(%L, %L)', (pg_temp.msg(5, 'موظف 1')).batch, '[]'));
select is((pg_temp.msg(5, 'موظف 1')).status, 'pending', 'والخدمة ما زالت تستلم: لا تُحسم');
select pg_temp.svc($$update public.wa_messages set claimed_at = now() - interval '4 minutes' where claimed_at is not null$$);
select pg_temp.svc(format('select private.wa_sync(%L, %L)', (pg_temp.msg(5, 'موظف 1')).batch, '[]'));
select is((pg_temp.msg(5, 'موظف 1')).status, 'failed', 'دفعة عند الخدمة وليست الرسالة فيها: لم تُقبل');

select * from finish();
rollback;
