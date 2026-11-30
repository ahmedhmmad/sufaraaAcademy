-- منح لاحقة لصلاحيات قائمة (D225)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('settings.ai', 'settings', true);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('admin', 'settings.ai'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'settings.ai', 'global', null, null, null);
