-- منح لاحقة لصلاحيات قائمة (D225.2)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('reports.import_teacher_sheet', 'reports', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('academy_director', 'reports.import_teacher_sheet'),
  ('admin', 'reports.import_teacher_sheet'),
  ('center_supervisor', 'reports.import_teacher_sheet'),
  ('general_supervisor', 'reports.import_teacher_sheet'),
  ('hifz_supervisor', 'reports.import_teacher_sheet'),
  ('secretary', 'reports.import_teacher_sheet'),
  ('teacher', 'reports.import_teacher_sheet'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('academy_director', 'reports.import_teacher_sheet', 'global', null, null, null),
  ('admin', 'reports.import_teacher_sheet', 'global', null, null, null),
  ('center_supervisor', 'reports.import_teacher_sheet', 'center', null, null, null),
  ('general_supervisor', 'reports.import_teacher_sheet', 'global', null, null, null),
  ('hifz_supervisor', 'reports.import_teacher_sheet', 'global', 'hifz', null, null),
  ('secretary', 'reports.import_teacher_sheet', 'global', null, null, null),
  ('teacher', 'reports.import_teacher_sheet', 'circle', null, null, null);
