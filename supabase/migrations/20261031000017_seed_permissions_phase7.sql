-- كتالوج الصلاحيات وصلاحيات الأدوار الافتراضية (المرحلة 7)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('requests.approve:admin', 'requests', false);

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'requests.approve:admin', 'global', null, null, null);
