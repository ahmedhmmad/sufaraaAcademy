-- منح لاحقة لصلاحيات قائمة (D95)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('admin', 'expenses.create'),
  ('general_supervisor', 'expenses.create'),
  ('secretary', 'expenses.create'),
  ('admin', 'finance.pay'),
  ('general_supervisor', 'finance.pay'),
  ('secretary', 'finance.pay'),
  ('admin', 'finance.post_entry'),
  ('general_supervisor', 'finance.post_entry'),
  ('secretary', 'finance.post_entry'),
  ('admin', 'finance.reverse'),
  ('general_supervisor', 'finance.reverse'),
  ('secretary', 'finance.reverse'),
  ('admin', 'fx.manage'),
  ('general_supervisor', 'fx.manage'),
  ('secretary', 'fx.manage'),
  ('admin', 'payroll.prepare'),
  ('general_supervisor', 'payroll.prepare'),
  ('secretary', 'payroll.prepare'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'expenses.create', 'global', null, null, null),
  ('general_supervisor', 'expenses.create', 'global', null, null, null),
  ('secretary', 'expenses.create', 'global', null, null, null),
  ('admin', 'finance.pay', 'global', null, null, null),
  ('general_supervisor', 'finance.pay', 'global', null, null, null),
  ('secretary', 'finance.pay', 'global', null, null, null),
  ('admin', 'finance.post_entry', 'global', null, null, null),
  ('general_supervisor', 'finance.post_entry', 'global', null, null, null),
  ('secretary', 'finance.post_entry', 'global', null, null, null),
  ('admin', 'finance.reverse', 'global', null, null, null),
  ('general_supervisor', 'finance.reverse', 'global', null, null, null),
  ('secretary', 'finance.reverse', 'global', null, null, null),
  ('admin', 'fx.manage', 'global', null, null, null),
  ('general_supervisor', 'fx.manage', 'global', null, null, null),
  ('secretary', 'fx.manage', 'global', null, null, null),
  ('admin', 'payroll.prepare', 'global', null, null, null),
  ('general_supervisor', 'payroll.prepare', 'global', null, null, null),
  ('secretary', 'payroll.prepare', 'global', null, null, null);
