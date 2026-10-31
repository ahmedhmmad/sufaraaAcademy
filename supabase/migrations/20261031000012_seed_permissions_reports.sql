-- كتالوج الصلاحيات وصلاحيات الأدوار الافتراضية (المرحلة 5)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('reports.export', 'reports', false);

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'reports.export', 'global', null, null, null),
  ('center_supervisor', 'reports.export', 'center', null, null, null),
  ('secretary', 'reports.export', 'global', null, null, null),
  ('teacher', 'reports.export', 'circle', null, null, null);
