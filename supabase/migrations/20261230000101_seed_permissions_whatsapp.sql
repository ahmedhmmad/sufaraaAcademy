-- منح لاحقة لصلاحيات قائمة (D298)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('whatsapp.send', 'whatsapp', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('academy_director', 'whatsapp.send'),
  ('admin', 'whatsapp.send'),
  ('general_supervisor', 'whatsapp.send'),
  ('secretary', 'whatsapp.send'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('academy_director', 'whatsapp.send', 'global', null, null, null),
  ('admin', 'whatsapp.send', 'global', null, null, null),
  ('general_supervisor', 'whatsapp.send', 'global', null, null, null),
  ('secretary', 'whatsapp.send', 'global', null, null, null);
