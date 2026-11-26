-- منح لاحقة لصلاحيات قائمة (D186)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('circles.teacher_open', 'circles', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('teacher', 'circles.teacher_open'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('teacher', 'circles.teacher_open', 'center', null, null, null);
