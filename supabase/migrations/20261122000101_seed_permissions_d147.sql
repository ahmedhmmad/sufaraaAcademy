-- منح لاحقة لصلاحيات قائمة (D147)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('students.teacher_edit', 'students', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('teacher', 'students.teacher_edit'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('teacher', 'students.teacher_edit', 'circle', null, null, null);
