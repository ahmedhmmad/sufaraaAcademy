-- D182 (spec/75): استيراد بيانات الطلاب من النموذج: مطابقة بالاسم+الميلاد+المركز، تخطيط بلا كتابة، إضافة/تحديث/تخطٍّ،
-- الفارغ لا يمسح، الإعادة بلا تغيير (idempotent)، الهوية المكررة تنبيه لا تعارض، لا حذف أبداً، رفض بلا صلاحية، سجل دفعات.
begin;
select plan(29);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.as_user(p uuid) returns void language plpgsql as $$
begin perform pg_temp.login(p); set local role authenticated; end $$;
create function pg_temp.as_owner() returns void language plpgsql as $$
begin reset role; end $$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'no_error'; exception when others then return sqlerrm; end $$;
create function pg_temp.row(p_res jsonb, p_row int) returns jsonb language sql as $$
  select x from jsonb_array_elements(p_res -> 'rows') x where (x ->> 'row')::int = p_row
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, birth_date) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'dir.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'معلم بلا صلاحية', 'tch.other', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'منار صالح', 'tch.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'ريما سالم الديب', '439090119', 'student', 'f', '2018-01-03'),
  ('a0000000-0000-0000-0000-000000000012', 'سمير مهند', '400000001', 'student', null, null),
  ('a0000000-0000-0000-0000-000000000013', 'ليان خالد', '400000002', 'student', 'f', '2017-05-05'),
  ('a0000000-0000-0000-0000-000000000014', 'ليان خالد', '400000003', 'student', 'f', '2019-05-05');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة منار', 'hifz', 'mixed', array['hifz']);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30);

-- الدفعة: ١ موجود بإملاء مختلف (ريم/ريما لا! الاسم نفسه بتاء مربوطة)، ٢ موجود بلا ميلاد، ٣ جديد، ٤ اسم يطابق اثنين (بلا ميلاد)، ٥ غامض محسوم بالميلاد
create function pg_temp.batch() returns jsonb language sql as $$
  select jsonb_build_array(
    jsonb_build_object('row', 2, 'source_rows', jsonb_build_array(2), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'ريما سالم الديب',
      'birth_date', '2018-01-03', 'gender', 'f', 'whatsapp', '+970599855518', 'delivery_mode', 'in_person', 'juz', 3, 'plan_quarters', 40,
      'ahkam', jsonb_build_array('qualifying'), 'other_courses', true, 'program_label', 'تحفيظ', 'program_code', 'hifz', 'joined_at', '2024-01-01',
      'teacher_name', 'منار صالح', 'id_enc', 'v1:a:b:c', 'id_last4', '0119', 'id_hash', repeat('a', 64), 'warnings', '[]'::jsonb),
    jsonb_build_object('row', 3, 'source_rows', jsonb_build_array(3), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'سمير مهند',
      'birth_date', '2016-02-02', 'gender', 'm', 'juz', null, 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', jsonb_build_array('تنبيه من الملف')),
    jsonb_build_object('row', 4, 'source_rows', jsonb_build_array(4), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'طالب جديد تماماً',
      'birth_date', '2015-01-01', 'gender', 'm', 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
    jsonb_build_object('row', 5, 'source_rows', jsonb_build_array(5), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'ليان خالد',
      'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
    jsonb_build_object('row', 6, 'source_rows', jsonb_build_array(6), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'ليان خالد',
      'birth_date', '2019-05-05', 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
    jsonb_build_object('row', 7, 'source_rows', jsonb_build_array(7), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'سمير مهند',
      'birth_date', '2016-02-02', 'id_enc', 'v1:a:b:c', 'id_last4', '0119', 'id_hash', repeat('a', 64), 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb)
  )
$$;

-- ١) رفض بلا صلاحية على المركز
select pg_temp.as_user('a0000000-0000-0000-0000-000000000002');
select is(pg_temp.row(private.students_form_run(pg_temp.batch(), false, repeat('1', 64), 'f.xlsx', 6), 2) ->> 'status', 'error', 'بلا صلاحية على المركز: الصف مرفوض');
select pg_temp.as_owner();

-- ٢) التخطيط لا يكتب شيئاً
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table plan1 as select private.students_form_run(pg_temp.batch(), false, repeat('1', 64), 'f.xlsx', 6) as res;
select pg_temp.as_owner();
select is((select count(*)::int from public.student_import_batches), 0, 'التخطيط لا يسجّل دفعة');
select is((select whatsapp from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), null, 'التخطيط لا يكتب في البيانات');
select is((select res -> 'summary' from plan1), '{"new": 1, "updated": 3, "unchanged": 1, "error": 1}'::jsonb, 'ملخص التخطيط: جديد/تحديث/دون تغيير/مرفوض');
select is(pg_temp.row((select res from plan1), 4) ->> 'status', 'new', 'غير الموجود = جديد');
select is(pg_temp.row((select res from plan1), 5) ->> 'status', 'error', 'اسم يطابق اثنين بلا ميلاد: مرفوض بوضوح');
select is(pg_temp.row((select res from plan1), 6) ->> 'status', 'unchanged', 'الميلاد يحسم الغامض ولا تغيير');

-- ٣) التطبيق
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table apply1 as select private.students_form_run(pg_temp.batch(), true, repeat('1', 64), 'f.xlsx', 6) as res;
select pg_temp.as_owner();
select is((select whatsapp from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), '+970599855518', 'التحديث كتب الواتساب');
select is((select ahkam_courses from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), array['qualifying'], 'الدورات');
select is((select other_courses from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), true, '«أخرى» محفوظة');
select is((select form_program from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), 'تحفيظ', 'البرنامج كما في النموذج');
select is((select joined_at from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), date '2024-01-01', 'تاريخ الالتحاق محفوظ');
select is((select quarters from public.student_month_plans where student_id = '51000000-0000-0000-0000-000000000001'), 40, 'خطة الشهر');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and circle_id = 'c1000000-0000-0000-0000-00000000000a' and status = 'active'), 1, 'سُجّل في حلقة محفظه');
select is((select national_id_last4 from public.profiles where id = 'a0000000-0000-0000-0000-000000000011'), '0119', 'الهوية حُفظت (آخر أربع)');
select is((select birth_date from public.profiles where id = 'a0000000-0000-0000-0000-000000000012'), date '2016-02-02', 'الميلاد الفارغ مُلئ');
select is((select gender from public.profiles where id = 'a0000000-0000-0000-0000-000000000012'), 'm', 'الجنس الفارغ مُلئ');
select ok((select (res -> 'rows') @> '[{"row": 7}]' from apply1) and (select pg_temp.row(res, 7) -> 'warnings' ->> 0 like '%مسجَّل لطالب آخر%' from apply1), 'هوية مسجّلة لطالب آخر: تنبيه ولم تُكتب');
select is((select count(*)::int from public.student_import_batches), 1, 'سُجّلت دفعة واحدة');

-- ٤) الإعادة: كله دون تغيير، ولا فارغ يمسح
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table apply2 as select private.students_form_run(pg_temp.batch(), true, repeat('1', 64), 'f.xlsx', 6) as res;
select pg_temp.as_owner();
select is((select res -> 'summary' from apply2), '{"new": 1, "updated": 0, "unchanged": 4, "error": 1}'::jsonb, 'إعادة الملف: لا تحديث (الجديد ما زال ينتظر حسابه)');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), 1, 'الإعادة لا تكرّر التسجيل');
select is((select count(*)::int from public.students where id::text like '51000000-%'), 4, 'لا حذف ولا إنشاء من الدالة نفسها');
select is((select memorized_juz::int from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), 3, 'القيم المحفوظة باقية');

-- ٥) فشل غير متوقع في صف يتراجع بالدفعة كلها (ذرية): الصف الأول سليم والثاني قيمة تخالف قيد القاعدة
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
select isnt(pg_temp.err($q$select private.students_form_run(jsonb_build_array(
  jsonb_build_object('row', 2, 'source_rows', jsonb_build_array(2), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'ليان خالد', 'birth_date', '2017-05-05',
    'whatsapp', '+970599000111', 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
  jsonb_build_object('row', 3, 'source_rows', jsonb_build_array(3), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'ليان خالد', 'birth_date', '2019-05-05',
    'juz', 99, 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb)), true, repeat('2', 64), 'bad.xlsx', 2)$q$), 'no_error'::text, 'قيمة تخالف قيد القاعدة: الدفعة تفشل');
select pg_temp.as_owner();
select is((select whatsapp from public.student_details where student_id = '51000000-0000-0000-0000-000000000003'), null, 'وتراجع الصف السليم معها: لا استيراد ناقص');

-- ٦) طالب قائم بالاسم نفسه في مركز آخر: لا يُنشأ له حساب جديد (D183)
insert into public.profiles (id, full_name, username, account_kind, gender, birth_date) values
  ('a0000000-0000-0000-0000-000000000015', 'مقيم في مركز ب', '400000009', 'student', 'm', '2012-02-02');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000015', 'c0000000-0000-0000-0000-00000000000b', current_date);
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table plan2 as select private.students_form_run(jsonb_build_array(
  jsonb_build_object('row', 2, 'source_rows', jsonb_build_array(2), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'مقيم في مركز ب', 'birth_date', '2012-02-02',
    'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb)), false, repeat('3', 64), 'x.xlsx', 1) as res;
select pg_temp.as_owner();
select is(pg_temp.row((select res from plan2), 2) ->> 'status', 'error', 'موجود في مركز آخر: لا حساب جديد');

-- ٧) مطابقة الاسم الأول والأخير بميلاد متساوٍ تعدّ الطالب نفسه، وبلا ميلاد يحسم تُرفض للمراجعة (D183)
insert into public.profiles (id, full_name, username, account_kind, gender, birth_date) values
  ('a0000000-0000-0000-0000-000000000016', 'أحمد وائل الغول', '400000010', 'student', 'm', '2012-07-07'),
  ('a0000000-0000-0000-0000-000000000017', 'فوزية شهوان', '400000011', 'student', 'f', null);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000006', 'a0000000-0000-0000-0000-000000000016', 'c0000000-0000-0000-0000-00000000000a', current_date),
  ('51000000-0000-0000-0000-000000000007', 'a0000000-0000-0000-0000-000000000017', 'c0000000-0000-0000-0000-00000000000a', current_date);
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table plan3 as select private.students_form_run(jsonb_build_array(
  jsonb_build_object('row', 2, 'source_rows', jsonb_build_array(2), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'أحمد وائل محمد نجيب الغول', 'birth_date', '2012-07-07',
    'juz', 5, 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
  jsonb_build_object('row', 3, 'source_rows', jsonb_build_array(3), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'فوزية مروان شهوان', 'birth_date', '2012-01-01',
    'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb)), false, repeat('4', 64), 'y.xlsx', 2) as res;
select pg_temp.as_owner();
select is(pg_temp.row((select res from plan3), 2) ->> 'student_id', '51000000-0000-0000-0000-000000000006', 'الاسم الأول والأخير + ميلاد متساوٍ: الطالب نفسه');
select is(pg_temp.row((select res from plan3), 3) ->> 'status', 'error', 'يشبه قائماً بلا ميلاد يحسم: للمراجعة');

-- ٨) الاسم نفسه (من ثلاث كلمات) بميلاد مختلف بخطأ إدخال: للمراجعة لا حساب جديد (D183)
insert into public.profiles (id, full_name, username, account_kind, gender, birth_date) values
  ('a0000000-0000-0000-0000-000000000018', 'أنس خليل أحمد داود', '400000012', 'student', 'm', '2019-10-24');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000008', 'a0000000-0000-0000-0000-000000000018', 'c0000000-0000-0000-0000-00000000000a', current_date);
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table plan4 as select private.students_form_run(jsonb_build_array(
  jsonb_build_object('row', 2, 'source_rows', jsonb_build_array(2), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'أنس خليل أحمد  داود', 'birth_date', '2019-01-24',
    'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb)), false, repeat('5', 64), 'z.xlsx', 1) as res;
select pg_temp.as_owner();
select is(pg_temp.row((select res from plan4), 2) ->> 'status', 'error', 'الاسم نفسه بميلاد مختلف: للمراجعة');

select * from finish();
rollback;
