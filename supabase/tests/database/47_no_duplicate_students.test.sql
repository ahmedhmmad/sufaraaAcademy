-- D118: لا يُنشأ طالب موجود في المركز (الاسم الكامل نفسه بعد التطبيع)
begin;
select plan(4);
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, birth_date) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'ناصر فارس سهيل النمنم', 'old.nasser', 'student', '2015-06-20');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001', 'aal2', 'users.create', 'c0000000-0000-0000-0000-00000000000a',
  '{"kind":"student","full_name":"ناصر  فارس سهيل النمنم","username":"tn.qr01"}'::jsonb), 'validation:duplicate_student', 'الاسم نفسه في المركز نفسه: مرفوض');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001', 'aal2', 'users.create', 'c0000000-0000-0000-0000-00000000000b',
  '{"kind":"student","full_name":"ناصر فارس سهيل النمنم","username":"tn.qr02"}'::jsonb), null, 'في مركز آخر: مسموح');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001', 'aal2', 'users.create', 'c0000000-0000-0000-0000-00000000000a',
  '{"kind":"student","full_name":"ناصر فارس سهيل النمنم","username":"tn.qr03","birth_date":"2016-01-01"}'::jsonb), null, 'وتاريخ ميلاد مختلف: شخص آخر');
select is(private.admin_op_check('a0000000-0000-0000-0000-000000000001', 'aal2', 'users.create', 'c0000000-0000-0000-0000-00000000000a',
  '{"kind":"student","full_name":"سمير مهند النمنم","username":"tn.qr04"}'::jsonb), null, 'اسم آخر: مسموح');
select * from finish();
rollback;
