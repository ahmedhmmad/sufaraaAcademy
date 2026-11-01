-- منح لاحقة لصلاحيات قائمة (D85)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'approvals.escalated', 'global', null, null, null);
