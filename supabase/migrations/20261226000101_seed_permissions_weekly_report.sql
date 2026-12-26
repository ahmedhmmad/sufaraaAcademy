-- منح لاحقة لصلاحيات قائمة (D289)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('weekly_report.approve', 'weekly_report', false),
  ('weekly_report.manage', 'weekly_report', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('academy_director', 'weekly_report.approve'),
  ('admin', 'weekly_report.approve'),
  ('general_supervisor', 'weekly_report.approve'),
  ('academy_director', 'weekly_report.manage'),
  ('admin', 'weekly_report.manage'),
  ('general_supervisor', 'weekly_report.manage'),
  ('secretary', 'weekly_report.manage'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('academy_director', 'weekly_report.approve', 'global', null, null, null),
  ('admin', 'weekly_report.approve', 'global', null, null, null),
  ('general_supervisor', 'weekly_report.approve', 'global', null, null, null),
  ('academy_director', 'weekly_report.manage', 'global', null, null, null),
  ('admin', 'weekly_report.manage', 'global', null, null, null),
  ('general_supervisor', 'weekly_report.manage', 'global', null, null, null),
  ('secretary', 'weekly_report.manage', 'global', null, null, null);
