-- منح لاحقة لصلاحيات قائمة (D174)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('students.edit_approved', 'students', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('admin', 'students.edit_approved'),
  ('center_supervisor', 'students.edit_approved'),
  ('teacher', 'students.edit_approved'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'students.edit_approved', 'global', null, null, null),
  ('center_supervisor', 'students.edit_approved', 'center', null, null, null),
  ('teacher', 'students.edit_approved', 'circle', null, null, null);
