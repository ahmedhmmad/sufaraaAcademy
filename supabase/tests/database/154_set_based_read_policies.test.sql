-- سياسات القراءة المحسوبة كمجموعة (20261223000201) تطابق دوال الصلاحية الأصلية لكل دور
begin;
select plan(17);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'رئيس التحفيظ', 'head.hifz', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مدير الدورات', 'head.course', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم تحفيظ', 'teacher.h', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلم دورة', 'teacher.c', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب تحفيظ', 'student.h', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب دورة', 'student.c', 'student');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'courses_supervisor');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000b', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000b', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b', 'حلقة الفجر', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000b', 'دورة التجويد', 'course');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000005', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000b', current_date - 400);
-- طالب أنشأه رئيس التحفيظ ولم يُسجَّل بعد
-- يُنسب الإنشاء إلى الفاعل في الجلسة (trg_stamp)، فنُنشئ باسم رئيس التحفيظ
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000013', 'طالب بلا حلقة', 'student.new', 'student');
insert into public.students (id, profile_id, home_center_id, joined_at) values ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000b', current_date - 10);


insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000d', 'مركز بلا علاقة', 'CD', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000021', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000022', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000023', 'ولي أمر', 'guard.one', 'guardian'),
  ('a0000000-0000-0000-0000-000000000024', 'طالب بلا مركز', 'student.free', 'student');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000021', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', current_date - 400),
  ('a0000000-0000-0000-0000-000000000022', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000024', 'c0000000-0000-0000-0000-00000000000a', current_date - 10);
insert into public.guardian_students (guardian_id, student_id) values
  ('a0000000-0000-0000-0000-000000000023', '51000000-0000-0000-0000-000000000001');

-- الفروق بين ما تعيده السياسة وما تقوله الدوال الأصلية (بالمستخدم الحالي)
create temp table seen (kind text, id uuid);
grant all on seen to authenticated;
create function pg_temp.diff(p uuid) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.login(p);
  truncate seen;
  set local role authenticated;
  insert into seen select 's', s.id from public.students s union all select 'p', x.id from public.profiles x union all select 'c', c.id from public.centers c;
  reset role;
  select coalesce(string_agg(q.kind || ':' || q.id, ','), '') into v from (
    (select * from seen except (
      select 's', s.id from public.students s where private.has_student_perm('students.read', s.id)
      union all select 'p', x.id from public.profiles x where private.can_see_profile(x.id)
      union all select 'c', c.id from public.centers c where private.has_permission('centers.read', c.id) or private.can_see_center_via_student(c.id)))
    union all
    ((select 's', s.id from public.students s where private.has_student_perm('students.read', s.id)
      union all select 'p', x.id from public.profiles x where private.can_see_profile(x.id)
      union all select 'c', c.id from public.centers c where private.has_permission('centers.read', c.id) or private.can_see_center_via_student(c.id))
     except select * from seen)) q(kind, id);
  return v;
end $$;
create function pg_temp.n(p uuid, k text) returns int language plpgsql as $$
begin perform pg_temp.diff(p); return (select count(*) from seen where kind = k); end $$;

select is(pg_temp.diff('a0000000-0000-0000-0000-000000000001'), '', 'مدير النظام: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000002'), '', 'رئيس التحفيظ: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000003'), '', 'مدير الدورات: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000004'), '', 'معلم التحفيظ: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000005'), '', 'معلم الدورة: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000011'), '', 'الطالب: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000021'), '', 'مشرف المركز: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000022'), '', 'مشرف مركز آخر: السياسة تطابق الدوال الأصلية');
select is(pg_temp.diff('a0000000-0000-0000-0000-000000000023'), '', 'ولي الأمر: السياسة تطابق الدوال الأصلية');

-- قيم صريحة: لا يكفي التطابق لو كان الطرفان فارغين
select is(pg_temp.n('a0000000-0000-0000-0000-000000000021', 's'), 3, 'مشرف المركز يرى طلاب مركزه الثلاثة فقط');
select is(pg_temp.n('a0000000-0000-0000-0000-000000000022', 's'), 1, 'ومشرف المركز الآخر يرى طالبه فقط');
select is(pg_temp.n('a0000000-0000-0000-0000-000000000004', 's'), 1, 'والمعلم يرى طالب حلقته فقط');
select is(pg_temp.n('a0000000-0000-0000-0000-000000000023', 's'), 1, 'وولي الأمر يرى ابنه فقط');
select is(pg_temp.n('a0000000-0000-0000-0000-000000000011', 'c'), 1, 'والطالب يرى مركزه فقط');

-- الحساب الموقوف لا يرى شيئاً، ومن كلمته مؤقتة يرى نفسه فقط
update public.profiles set active = false where id = 'a0000000-0000-0000-0000-000000000021';
select is(pg_temp.n('a0000000-0000-0000-0000-000000000021', 's') + pg_temp.n('a0000000-0000-0000-0000-000000000021', 'p') + pg_temp.n('a0000000-0000-0000-0000-000000000021', 'c'), 0, 'المعطَّل لا يرى شيئاً');
update public.profiles set must_change_password = true where id = 'a0000000-0000-0000-0000-000000000022';
select is(pg_temp.n('a0000000-0000-0000-0000-000000000022', 'p'), 1, 'وصاحب الكلمة المؤقتة يرى ملفه وحده');

-- لا رجوع إلى الفحص صفاً صفاً
select is((select count(*)::int from pg_policies where schemaname = 'public' and policyname in ('students_select', 'profiles_select', 'centers_select')
  and qual ~ 'has_student_perm|can_see_profile|can_see_center_via_student'), 0, 'السياسات الثلاث بلا فحص لكل صف');

select * from finish();
rollback;
