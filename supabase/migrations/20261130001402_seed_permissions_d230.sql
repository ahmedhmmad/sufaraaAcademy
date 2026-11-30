-- منح لاحقة لصلاحيات قائمة (D230)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('settings.rakeeza', 'settings', true);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('admin', 'settings.rakeeza'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'settings.rakeeza', 'global', null, null, null);
