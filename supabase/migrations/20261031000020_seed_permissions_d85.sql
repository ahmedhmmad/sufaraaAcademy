-- منح لاحقة لصلاحيات قائمة (D85)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('admin', 'approvals.escalated'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'approvals.escalated', 'global', null, null, null);
