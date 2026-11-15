-- منح لاحقة لصلاحيات قائمة (D103)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('staff.transfer', 'staff', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('admin', 'staff.transfer'),
  ('general_supervisor', 'staff.transfer'),
  ('secretary', 'staff.transfer'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'staff.transfer', 'global', null, null, null),
  ('general_supervisor', 'staff.transfer', 'global', null, null, null),
  ('secretary', 'staff.transfer', 'global', null, null, null);
