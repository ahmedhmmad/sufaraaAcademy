-- spec/127: التقرير الإداري الأسبوعي (AC-WR1 إلى AC-WR6 وAC-WR8)
begin;
select plan(44);
create function pg_temp.login(p int) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-00000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;
-- سبت الأسبوع الماضي
-- بتاريخ القاهرة كالدالة المختبَرة: تاريخ الخادم (UTC) يتأخر عنه ليلة السبت فيختلف الأسبوع
create function pg_temp.w() returns date language sql as $$ select d - (extract(isodow from d)::int + 1) % 7 - 7 from (select (now() at time zone 'Africa/Cairo')::date as d) t $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف عام', 'general.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'سكرتير', 'sec.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مدير الأكاديمية', 'director.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف مركز', 'center.sup', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'general_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'secretary'), ('a0000000-0000-0000-0000-000000000005', 'academy_director');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'حلقة 1', 'hifz'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'حلقة 2', 'hifz'),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'دورة 1', 'course'),
  ('c1000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'حلقة ب', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from)
  select id, 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 60 from public.circles where id::text like 'c1000000%';
insert into public.profiles (id, full_name, username, account_kind)
  select ('b0000000-0000-0000-0000-00000000000' || n)::uuid, 'طالب ' || n, 'student.' || n, 'student' from generate_series(1, 3) n;
insert into public.students (id, profile_id, home_center_id)
  select ('d0000000-0000-0000-0000-00000000000' || n)::uuid, ('b0000000-0000-0000-0000-00000000000' || n)::uuid, 'c0000000-0000-0000-0000-00000000000a' from generate_series(1, 3) n;
insert into public.enrollments (student_id, circle_id, center_id, start_date) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('d0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('d0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('d0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
-- حلقة 1: حاضران وغائب في الأسبوع، وسجل خارجه لا يُحسب. حلقة 2: عمل ملغى فقط. الدورة: أسبوع مرصود 2 حضور و1 غياب
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', pg_temp.w(), 'present', 'a0000000-0000-0000-0000-000000000004'),
  ('d0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', pg_temp.w() + 6, 'present', 'a0000000-0000-0000-0000-000000000004'),
  ('d0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', pg_temp.w(), 'absent', 'a0000000-0000-0000-0000-000000000004'),
  ('d0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', pg_temp.w() - 1, 'present', 'a0000000-0000-0000-0000-000000000004');
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, voided_at, voided_by, void_reason) values
  ('d0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000004', pg_temp.w() + 1, 'new_memorization', 4, now(), 'a0000000-0000-0000-0000-000000000001', 'خطأ');
insert into public.weekly_attendance (student_id, circle_id, center_id, week_start, week_end, days_present, days_absent, entered_by) values
  ('d0000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', pg_temp.w(), pg_temp.w() + 6, 2, 1, 'a0000000-0000-0000-0000-000000000004');
insert into public.monthly_reports (circle_id, center_id, teacher_id, period) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', date_trunc('month', pg_temp.w() + 6)::date);

create temp table t (id uuid, v int);
grant all on t to authenticated;
create function pg_temp.f(p_kind text, p_center text, p_metric text, p_field text) returns text language sql as $$
  select x ->> p_field from jsonb_array_elements(public.get_weekly_admin_report((select id from t)) -> 'facts') x
   where x ->> 'kind' = p_kind and x ->> 'metric' = p_metric and x ->> 'center_id' = 'c0000000-0000-0000-0000-00000000000' || p_center $$;
create function pg_temp.ver() returns int language sql as $$ select (public.get_weekly_admin_report((select id from t)) ->> 'version')::int $$;

-- الصلاحية
select pg_temp.login(4); set local role authenticated;
select throws_ok($$select public.create_weekly_admin_report(pg_temp.w())$$, 'P0001', 'forbidden', 'المعلم لا يُنشئ');
select throws_ok($$select public.list_weekly_admin_reports()$$, 'P0001', 'forbidden', 'ولا يرى القائمة');
reset role; select pg_temp.login(6); set local role authenticated;
select throws_ok($$select public.list_weekly_admin_reports()$$, 'P0001', 'forbidden', 'ولا مشرف المركز');
reset role; select pg_temp.login(3); set local role authenticated;
select throws_ok($$select * from public.weekly_admin_reports$$, '42501', null, 'لا قراءة مباشرة للجدول');
select throws_ok($$select public.create_weekly_admin_report(pg_temp.w() + 1)$$, 'P0001', 'validation_failed', 'الأسبوع يبدأ بالسبت');
select throws_ok($$select public.create_weekly_admin_report(pg_temp.w() + 14)$$, 'P0001', 'validation_failed', 'ولا أسبوع قادم');
insert into t select (public.create_weekly_admin_report(pg_temp.w()) ->> 'id')::uuid;
select isnt((select id from t), null, 'السكرتير يُنشئ');
select is(public.create_weekly_admin_report(pg_temp.w()) ->> 'id', (select id::text from t), 'تقرير واحد للأسبوع');

-- الأرقام
select is(pg_temp.f('hifz', 'a', 'circles', 'site'), '2', 'حلقات التحفيظ وحدها');
select is(pg_temp.f('course', 'a', 'circles', 'site'), '1', 'والدورات منفصلة');
select is(pg_temp.f('hifz', 'a', 'students', 'site'), '3', 'الطلاب المنضمون');
select is(pg_temp.f('hifz', 'a', 'recorded', 'site'), '1', 'العمل الملغى ليس تسجيلاً');
select is(pg_temp.f('hifz', 'a', 'present', 'site'), '2', 'الحاضر في الأسبوع وحده');
select is(pg_temp.f('hifz', 'a', 'marks', 'site'), '3', 'والمسجَّل');
select is(pg_temp.f('course', 'a', 'present', 'site') || '/' || pg_temp.f('course', 'a', 'marks', 'site'), '2/3', 'الرصد الأسبوعي للدورة');
select is(pg_temp.f('hifz', 'a', 'reports_draft', 'site'), '1', 'مسودة تقرير الشهر');
select is(pg_temp.f('hifz', 'b', 'marks', 'site'), '0', 'مركز بلا تسجيل');
reset role; select pg_temp.login(1); set local role authenticated;
select is((select count(*)::int from jsonb_array_elements(public.circle_recording_report(pg_temp.w(), pg_temp.w() + 6, null, 'hifz') -> 'circles') c
            where exists (select 1 from jsonb_array_elements(c -> 'days') d where (d ->> 'recorded')::int > 0)),
          (select sum(value)::int from (select pg_temp.f('hifz', c, 'recorded', 'site')::int as value from unnest(array['a', 'b']) c) s), 'تطابق «متابعة التسجيل»');

-- التعديل
reset role; select pg_temp.login(3); set local role authenticated;
select throws_ok($$select public.set_weekly_admin_facts((select id from t), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"present": 9}', '{"present": 2}')$$, 'P0001', 'validation_failed', 'الحاضر لا يزيد على المسجَّل');
select throws_ok($$select public.set_weekly_admin_facts((select id from t), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"recorded": 5}', '{"recorded": 1}')$$, 'P0001', 'validation_failed', 'ولا «سجّلت» على النشطة');
select throws_ok($$select public.set_weekly_admin_facts((select id from t), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"marks": -1}', '{"marks": 3}')$$, 'P0001', 'validation_failed', 'ولا سالب');
select lives_ok($$select public.set_weekly_admin_facts((select id from t), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"present": 9, "marks": 10}', '{"present": 2, "marks": 3}', 'كشف ورقي')$$, 'تعديل القيمتين معاً');
select is(pg_temp.f('hifz', 'a', 'present', 'edited') || '/' || pg_temp.f('hifz', 'a', 'present', 'site'), '9/2', 'القيمتان محفوظتان');
select is(pg_temp.f('hifz', 'a', 'present', 'by'), 'سكرتير', 'واسم من عدّل');
select throws_ok($$select public.set_weekly_admin_facts((select id from t), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"present": 5}', '{"present": 2}')$$, 'P0001', 'stale_version', 'من يرى قيمة قديمة لا يمحو تعديل غيره');
reset role;
select is((select count(*)::int from public.student_attendance where circle_id = 'c1000000-0000-0000-0000-000000000001'), 4, 'سجلات الحضور لم تُمس');
select is((select count(*)::int from audit.audit_log where entity_type = 'weekly_admin_report_facts'), 2, 'التدقيق للتعديل وحده');
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('d0000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', pg_temp.w() + 2, 'present', 'a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.f('hifz', 'a', 'present', 'site'), '2', 'اللقطة لا تتغير وحدها');
select lives_ok($$select public.refresh_weekly_admin_facts((select id from t), pg_temp.ver())$$, 'تحديث الأرقام');
select is(pg_temp.f('hifz', 'a', 'present', 'site') || '/' || pg_temp.f('hifz', 'a', 'present', 'edited') || '/' || pg_temp.f('hifz', 'a', 'present', 'site_at_edit'), '3/9/2', 'تجدّدت قيمة الموقع وبقي التعديل ومعه قيمة الموقع وقته');
select lives_ok($$select public.set_weekly_admin_facts((select id from t), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"present": null, "marks": null}', '{"present": 9, "marks": 10}')$$, 'إرجاع قيمة الموقع');
select is(pg_temp.f('hifz', 'a', 'present', 'edited'), null, 'أُزيل التعديل');

-- النص والتزامن
select throws_ok($$select public.approve_weekly_admin_report((select id from t), pg_temp.ver())$$, 'P0001', 'forbidden', 'السكرتير لا يعتمد');
update t set v = pg_temp.ver() where true;
select lives_ok($$select public.save_weekly_admin_report((select id from t), (select v from t), 'ملخص', '[{"title":"زيارة","details":"حلقات","status":"done"},{"title":"","details":""}]', '[{"title":"متابعة"}]', null)$$, 'حفظ النص');
select is(jsonb_array_length(public.get_weekly_admin_report((select id from t)) -> 'works'), 1, 'الصف الفارغ يُسقط');
select throws_ok($$select public.save_weekly_admin_report((select id from t), (select v from t), 'آخر', '[]', '[]', null)$$, 'P0001', 'stale_version', 'حفظ من نسخة قديمة مرفوض');
select throws_ok($$select public.save_weekly_admin_report((select id from t), pg_temp.ver(), '', '[{"title":"س","status":"x"}]', '[]', null)$$, 'P0001', 'validation_failed', 'حالة مجهولة مرفوضة');
select throws_ok($$select public.set_weekly_admin_hidden((select id from t), pg_temp.ver(), array['all'])$$, 'P0001', 'validation_failed', 'مفتاح إخفاء مجهول مرفوض');

-- الاعتماد
reset role; select pg_temp.login(5); set local role authenticated;
select lives_ok($$select public.approve_weekly_admin_report((select id from t), pg_temp.ver())$$, 'مدير الأكاديمية يعتمد');
select throws_ok($$select public.refresh_weekly_admin_facts((select id from t), pg_temp.ver())$$, 'P0001', 'invalid_state', 'المعتمد لا تُحدَّث أرقامه');
select throws_ok($$select public.set_weekly_admin_facts((select id from t), 'hifz', 'c0000000-0000-0000-0000-00000000000a', '{"students": 5}', '{"students": 3}')$$, 'P0001', 'invalid_state', 'ولا تُعدَّل قيمه');
select throws_ok($$select public.reopen_weekly_admin_report((select id from t), pg_temp.ver(), ' ')$$, 'P0001', 'validation_failed', 'إعادة الفتح بسبب');
select is((public.reopen_weekly_admin_report((select id from t), pg_temp.ver(), 'تصحيح') ->> 'version') is not null, true, 'وبالسبب تُفتح');
reset role;
-- اتصال الموقع يحمّل safeupdate فيرفض update وdelete بلا where، واتصال الاختبار لا يحمّله: يُفحص نص الدوال كلها
select is_empty($q$
  select p.oid::regprocedure::text
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace,
         regexp_matches(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'),
           '((?:\mupdate\s+[a-z_0-9.]+(?:\s+(?:as\s+)?[a-z_0-9]+)?\s+set\M|\mdelete\s+from\M)[^;]*;)', 'gi') m
   where n.nspname in ('public', 'private', 'audit') and m[1] !~* '\mwhere\M' $q$,
  'لا دالة فيها update أو delete بلا where (يرفضها اتصال الموقع)');

select * from finish();
rollback;
