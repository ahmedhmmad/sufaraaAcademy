-- منح لاحقة لصلاحيات قائمة (D286)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('courses.request', 'courses', false),
  ('courses.request_approve', 'courses', false),
  ('courses.request_approve:center', 'courses', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('center_supervisor', 'courses.request_approve:center'),
  ('courses_supervisor', 'courses.request_approve'),
  ('teacher', 'courses.request'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('center_supervisor', 'courses.request_approve:center', 'center', null, null, null),
  ('courses_supervisor', 'courses.request_approve', 'global', null, null, null),
  ('teacher', 'courses.request', 'center', null, null, null);
