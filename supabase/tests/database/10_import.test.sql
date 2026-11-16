-- 3G: استيراد أعمال الطلاب وحضور المعلمين من ملف: تحقق ثم تنفيذ ذري، وملف مكرر، وتكرار صف، وإلغاء استيراد كامل
begin;
select plan(31);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 90);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 60);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 60 from generate_series(1, 7) d;

create function pg_temp.rows_ok() returns jsonb language sql as $$
  select jsonb_build_array(
    jsonb_build_object('row', 2, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', (current_date - 3)::text, 'kind', 'new_memorization', 'quarters', 4),
    jsonb_build_object('row', 3, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', (current_date - 2)::text, 'kind', 'review', 'quarters', 8, 'note', 'مراجعة'))
$$;
create function pg_temp.sha(c char) returns text language sql as $$ select repeat(c::text, 64) $$;

-- ======================= الصلاحيات =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), pg_temp.rows_ok())$$), 'forbidden', 'مشرف المركز لا يستورد أعمالاً تاريخية');
select is(pg_temp.err($$select public.import_teacher_attendance('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), '[]'::jsonb)$$), 'forbidden', 'ولا حضور المعلمين');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
set local role authenticated;
reset role;
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'work.record_past_day', 'c0000000-0000-0000-0000-00000000000a', 'aal1'),
  'D77: المدير بلا MFA يملك صلاحية الاستيراد');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;

-- ======================= أعمال الطلاب: التحقق ثم التنفيذ =======================
select is(pg_temp.err($$select public.import_student_work('c0000000-0000-0000-0000-00000000000a', 'xyz', pg_temp.rows_ok())$$), 'validation_failed', 'بصمة ملف غير صالحة');
select is(pg_temp.err($$select public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), '[]'::jsonb)$$), 'validation_failed', 'ملف بلا صفوف');
select is((public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), pg_temp.rows_ok()) ->> 'applied')::boolean, false, 'التحقق التجريبي (الافتراضي) لا يطبّق');
select is((public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), pg_temp.rows_ok()) ->> 'count')::int, 2, 'ويعدّ الصفوف');
reset role;
select is((select count(*)::int from public.student_work), 0, 'ولا أثر في الجداول');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;

-- صفوف بأخطاء متنوعة: تُجمع كلها، ولا يُطبَّق شيء حتى لو كان بعضها صالحاً (ذرّية)
select is(
  (public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('b'),
    pg_temp.rows_ok() || jsonb_build_array(
      jsonb_build_object('row', 4, 'username', 'nobody', 'circle', 'حلقة أ1', 'work_date', (current_date - 3)::text, 'kind', 'review', 'quarters', 4),
      jsonb_build_object('row', 5, 'username', 'student.one', 'circle', 'لا توجد', 'work_date', (current_date - 3)::text, 'kind', 'review', 'quarters', 4),
      jsonb_build_object('row', 6, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', 'ليس-تاريخ', 'kind', 'review', 'quarters', 4),
      jsonb_build_object('row', 7, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', (current_date - 3)::text, 'kind', 'review', 'quarters', 0),
      jsonb_build_object('row', 8, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', (current_date + 2)::text, 'kind', 'review', 'quarters', 4)),
    false) -> 'errors') #>> '{0,row}', '4', 'أول خطأ في الصف 4');
select is(jsonb_array_length(public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('b'),
    pg_temp.rows_ok() || jsonb_build_array(
      jsonb_build_object('row', 4, 'username', 'nobody', 'circle', 'حلقة أ1', 'work_date', (current_date - 3)::text, 'kind', 'review', 'quarters', 4),
      jsonb_build_object('row', 5, 'username', 'student.one', 'circle', 'لا توجد', 'work_date', (current_date - 3)::text, 'kind', 'review', 'quarters', 4),
      jsonb_build_object('row', 6, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', 'ليس-تاريخ', 'kind', 'review', 'quarters', 4),
      jsonb_build_object('row', 7, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', (current_date - 3)::text, 'kind', 'review', 'quarters', 0),
      jsonb_build_object('row', 8, 'username', 'student.one', 'circle', 'حلقة أ1', 'work_date', (current_date + 2)::text, 'kind', 'review', 'quarters', 4)),
    false) -> 'errors'), 5, 'كل الأخطاء الخمسة تُجمع (طالب/حلقة/تاريخ/مقدار/مستقبل)');
reset role;
select is((select count(*)::int from public.student_work), 0, 'الذرّية: لا شيء طُبِّق رغم صلاحية صفين');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('c'),
  pg_temp.rows_ok() || pg_temp.rows_ok(), false) -> 'errors') #>> '{0,reason}', 'duplicate_row_in_file', 'تكرار الصف داخل الملف نفسه');

-- التطبيق
select is((public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), pg_temp.rows_ok(), false) ->> 'applied')::boolean, true, 'التطبيق الناجح');
reset role;
select is((select count(*)::int from public.student_work where import_job_id is not null), 2, 'صفان بمعرّف الاستيراد');
select is((select total_new_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 4::numeric, 'والتقدم يُعاد حسابه');
select is((select count(*)::int from public.import_jobs where status = 'applied'), 1, 'مهمة استيراد واحدة');
select is((select entered_by from public.student_work limit 1), 'a0000000-0000-0000-0000-000000000001'::uuid, 'والمُدخِل هو المدير');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), pg_temp.rows_ok(), false)$$), 'conflict|file_already_imported', 'الملف نفسه لا يُطبَّق مرتين');
select is((public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), pg_temp.rows_ok(), false, true) -> 'errors') #>> '{0,reason}', 'duplicate_suspect', 'ومع السماح تُكشف الصفوف المكررة فرادى');

-- ======================= الإلغاء الكامل =======================
select is(pg_temp.err($$select public.void_import((select id from public.import_jobs limit 1), 'x')$$), 'validation_failed', 'سبب الإلغاء إلزامي');
select is((public.void_import((select id from public.import_jobs limit 1), 'استيراد خاطئ') ->> 'affected_rows')::int, 2, 'إلغاء الاستيراد كله');
reset role;
select is((select count(*)::int from public.student_work where voided_at is null), 0, 'كل سجلاته ملغاة');
select is((select total_new_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 0::numeric, 'والتقدم أُعيد حسابه');
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.void_import((select id from public.import_jobs limit 1), 'مرة ثانية')$$), 'invalid_state|import_already_voided', 'لا إلغاء مرتين');
select is((public.import_student_work('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('a'), pg_temp.rows_ok(), false) ->> 'applied')::boolean, true, 'بعد الإلغاء يمكن استيراد الملف من جديد');

-- ======================= حضور المعلمين =======================
select is((public.import_teacher_attendance('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('d'),
  jsonb_build_array(
    jsonb_build_object('row', 2, 'username', 'teacher.one', 'work_date', (current_date - 5)::text, 'status', 'present'),
    jsonb_build_object('row', 3, 'username', 'teacher.one', 'work_date', (current_date - 4)::text, 'status', 'excused'))) ->> 'applied')::boolean, false, 'تحقق حضور المعلمين لا يطبّق');
select is((public.import_teacher_attendance('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('d'),
  jsonb_build_array(
    jsonb_build_object('row', 2, 'username', 'teacher.one', 'work_date', (current_date - 5)::text, 'status', 'present'),
    jsonb_build_object('row', 3, 'username', 'nobody', 'work_date', (current_date - 4)::text, 'status', 'present'),
    jsonb_build_object('row', 4, 'username', 'teacher.one', 'work_date', (current_date - 4)::text, 'status', 'sick')), false) -> 'errors') #>> '{0,reason}', 'teacher_not_found', 'أخطاء الحضور: معلم غير موجود');
select is((public.import_teacher_attendance('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('d'),
  jsonb_build_array(
    jsonb_build_object('row', 2, 'username', 'teacher.one', 'work_date', (current_date - 5)::text, 'status', 'present'),
    jsonb_build_object('row', 3, 'username', 'teacher.one', 'work_date', (current_date - 4)::text, 'status', 'excused')), false) ->> 'applied')::boolean, true, 'تطبيق حضور المعلمين');
select is((select count(*)::int from public.teacher_attendance where import_job_id is not null), 2, 'سجلان بمعرّف الاستيراد');
select is((public.import_teacher_attendance('c0000000-0000-0000-0000-00000000000a', pg_temp.sha('e'),
  jsonb_build_array(jsonb_build_object('row', 2, 'username', 'teacher.one', 'work_date', (current_date - 5)::text, 'status', 'absent')), false) -> 'errors') #>> '{0,reason}', 'duplicate_suspect', 'لا يُكتب فوق سجل حضور قائم');
select is((public.void_import((select id from public.import_jobs where kind = 'teacher_attendance' limit 1), 'استيراد خاطئ') ->> 'affected_rows')::int, 2, 'إلغاء استيراد الحضور يزيل سجلاته');

select * from finish();
rollback;
