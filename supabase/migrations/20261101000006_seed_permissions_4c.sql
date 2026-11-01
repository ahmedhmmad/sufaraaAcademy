-- منح لاحقة لصلاحيات قائمة (D90)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('course_results.approve:center', 'course_results', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('center_supervisor', 'course_results.approve:center'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('center_supervisor', 'course_results.approve:center', 'center', null, null, null);
