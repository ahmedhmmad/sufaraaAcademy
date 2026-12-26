-- منح لاحقة لصلاحيات قائمة (D291)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('courses_supervisor', 'weekly_report.manage'),
  ('hifz_supervisor', 'weekly_report.manage'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('courses_supervisor', 'weekly_report.manage', 'global', 'course', null, null),
  ('hifz_supervisor', 'weekly_report.manage', 'global', 'hifz', null, null);
