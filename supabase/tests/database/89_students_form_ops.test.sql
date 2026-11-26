-- D183: دوال تشغيلة المشغّل: إنشاء حساب طالب، وتحويل اسم الدخول إلى الهوية، وحصرها بمدير عام.
begin;
select plan(8);

create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'no_error'; exception when others then return sqlerrm; end $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'dir.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'معلم', 'tch.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب قديم', 'old.name', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب آخر', 'other.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date);
update public.profiles set national_id_hash = repeat('a', 64), national_id_enc = convert_to('v1:x:y:z', 'UTF8'), national_id_last4 = '5678' where id = 'a0000000-0000-0000-0000-000000000011';

select isnt(pg_temp.err($q$select private.ops_create_student('a0000000-0000-0000-0000-000000000002', gen_random_uuid(), 'c0000000-0000-0000-0000-00000000000a', 'جديد', '123456789', 'm', null)$q$), 'no_error'::text, 'غير المدير مرفوض');
select isnt(private.ops_create_student('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000021', 'c0000000-0000-0000-0000-00000000000a', 'طالب جديد تماماً', '123456789', 'm', date '2015-01-01'), null, 'إنشاء طالب جديد');
select is((select username from public.profiles where id = 'a0000000-0000-0000-0000-000000000021'), '123456789', 'اسم الدخول = الهوية');
select is((select must_change_password from public.profiles where id = 'a0000000-0000-0000-0000-000000000021'), true, 'إلزام تغيير الكلمة');
select isnt(pg_temp.err($q$select private.ops_create_student('a0000000-0000-0000-0000-000000000001', gen_random_uuid(), 'c0000000-0000-0000-0000-00000000000a', 'طالب جديد تماماً', '987654321', 'm', date '2015-01-01')$q$), 'no_error'::text, 'D118: لا مكرر في المركز');

select is(private.ops_apply_student_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', '435678123', repeat('a', 64)) ->> 'old_username', 'old.name', 'تحويل اسم الدخول إلى الهوية');
select isnt(pg_temp.err($q$select private.ops_apply_student_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000012', '435678124', repeat('b', 64))$q$), 'no_error'::text, 'بصمة لا تطابق المحفوظة: مرفوض');
select isnt(pg_temp.err($q$select private.ops_apply_student_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'abc', repeat('a', 64))$q$), 'no_error'::text, 'اسم دخول ليس هوية: مرفوض');

select * from finish();
rollback;
