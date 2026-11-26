-- D184: طابور مراجعة صفوف الاستيراد المحجوزة: يُدرَج عند التطبيق بمرشحيه، ويُحسم بالربط أو الإنشاء أو التخطي، ولا يُحسم مرتين،
-- والصلاحية بمركز الصف، والمحجوز لا يتكرر في الطابور عند إعادة الرفع.
begin;
select plan(16);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;
create function pg_temp.as_user(p uuid) returns void language plpgsql as $$ begin perform pg_temp.login(p); set local role authenticated; end $$;
create function pg_temp.as_owner() returns void language plpgsql as $$ begin reset role; end $$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'no_error'; exception when others then return sqlerrm; end $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, birth_date) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'dir.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'معلم مركز ب', 'tch.b', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'أنس خليل أحمد داود', '400000001', 'student', 'm', '2019-10-24'),
  ('a0000000-0000-0000-0000-000000000012', 'مقيم في مركز ب', '400000002', 'student', 'f', '2012-02-02');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000b', current_date);

create function pg_temp.batch() returns jsonb language sql as $$
  select jsonb_build_array(
    jsonb_build_object('row', 2, 'source_rows', jsonb_build_array(2), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'أنس خليل أحمد داود', 'birth_date', '2019-01-24',
      'whatsapp', '+970599000001', 'juz', 4, 'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
    jsonb_build_object('row', 3, 'source_rows', jsonb_build_array(3), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'مقيم في مركز ب', 'birth_date', '2012-02-02',
      'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
    jsonb_build_object('row', 4, 'source_rows', jsonb_build_array(4), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'طالب بلا هوية', 'birth_date', '2015-05-05',
      'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb),
    jsonb_build_object('row', 5, 'source_rows', jsonb_build_array(5), 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'full_name', 'صف محجوز بقرار', 'birth_date', '2014-04-04', 'force_review', true,
      'ahkam', '[]'::jsonb, 'other_courses', false, 'warnings', '[]'::jsonb))
$$;

select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table run1 as select private.students_form_run(pg_temp.batch(), true, repeat('1', 64), 'f.xlsx', 4) as res;
select pg_temp.as_owner();
select is((select count(*)::int from public.student_import_review where status = 'open'), 4, 'الصفوف الأربعة المحجوزة دخلت الطابور');
select is((select category from public.student_import_review where row_no = 2), 'similar', 'يشبه قائماً: similar');
select is((select category from public.student_import_review where row_no = 3), 'other_center', 'في مركز آخر: other_center');
select is((select category from public.student_import_review where row_no = 4), 'no_id', 'جديد بلا هوية: no_id');
select is((select category from public.student_import_review where row_no = 5), 'held', 'محجوز بقرار المشغّل: held');
select is((select jsonb_array_length(candidates) from public.student_import_review where row_no = 2), 1, 'المرشح الشبيه مذكور');

-- إعادة الرفع لا تكرّر الطابور
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
create temp table run2 as select private.students_form_run(pg_temp.batch(), true, repeat('1', 64), 'f.xlsx', 4) as res;
select pg_temp.as_owner();
select is((select count(*)::int from public.student_import_review where status = 'open'), 4, 'إعادة الرفع لا تكرّر الطابور');

-- لا صلاحية على مركز الصف
select pg_temp.as_user('a0000000-0000-0000-0000-000000000002');
select isnt(pg_temp.err($q$select private.review_resolve((select id from public.student_import_review where row_no = 2), 'skip', null, null)$q$), 'no_error'::text, 'بلا صلاحية على المركز: مرفوض');
select pg_temp.as_owner();

-- الربط بالقائم: يُثري ولا ينشئ
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
select is(private.review_resolve((select id from public.student_import_review where row_no = 2), 'link', '51000000-0000-0000-0000-000000000001', null) ->> 'ok', 'true', 'الربط ناجح');
select pg_temp.as_owner();
select is((select whatsapp from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), '+970599000001', 'بيانات الصف طُبِّقت على القائم');
select is((select status from public.student_import_review where row_no = 2), 'resolved', 'علّم محسوماً');
select is((select count(*)::int from public.students where id::text like '51000000-%'), 2, 'لم يُنشأ طالب');

-- لا حسم مرتين
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
select isnt(pg_temp.err($q$select private.review_resolve((select id from public.student_import_review where row_no = 2), 'skip', null, null)$q$), 'no_error'::text, 'لا حسم مرتين');

-- الإنشاء بقرار المدير: بالهوية اسماً للدخول
select is(private.review_create((select id from public.student_import_review where row_no = 4), 'a0000000-0000-0000-0000-000000000031', '439090119',
  jsonb_build_object('id_enc', 'v1:a:b:c', 'id_last4', '0119', 'id_hash', repeat('d', 64))) ->> 'created', 'true', 'إنشاء طالب جديد بقرار');
select pg_temp.as_owner();
select is((select username || '|' || must_change_password::text from public.profiles where id = 'a0000000-0000-0000-0000-000000000031'), '439090119|true', 'اسم الدخول = الهوية مع إلزام تغيير الكلمة');

-- التخطي
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
select is(private.review_resolve((select id from public.student_import_review where row_no = 5), 'skip', null, null) ->> 'ok', 'true', 'التخطي');
select pg_temp.as_owner();

select * from finish();
rollback;
