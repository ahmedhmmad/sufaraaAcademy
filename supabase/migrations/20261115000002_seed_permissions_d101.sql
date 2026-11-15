-- منح لاحقة لصلاحيات قائمة (D101)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('center_supervisor', 'circles.manage'),
  ('center_supervisor', 'courses.manage'),
  ('center_supervisor', 'staff.manage'),
  ('center_supervisor', 'students.manage'),
  ('center_supervisor', 'users.create_guardian'),
  ('center_supervisor', 'users.create_staff'),
  ('center_supervisor', 'users.create_student'),
  ('center_supervisor', 'users.disable'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('center_supervisor', 'circles.manage', 'center', null, null, null),
  ('center_supervisor', 'courses.manage', 'center', null, null, null),
  ('center_supervisor', 'staff.manage', 'center', null, null, null),
  ('center_supervisor', 'students.manage', 'center', null, null, null),
  ('center_supervisor', 'users.create_guardian', 'center', null, null, null),
  ('center_supervisor', 'users.create_staff', 'center', null, null, null),
  ('center_supervisor', 'users.create_student', 'center', null, null, null),
  ('center_supervisor', 'users.disable', 'center', null, null, null);
