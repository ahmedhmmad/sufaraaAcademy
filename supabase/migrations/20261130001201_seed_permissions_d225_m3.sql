-- منح لاحقة لصلاحيات قائمة (D225.3)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('students.create_from_sheet', 'students', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('academy_director', 'students.create_from_sheet'),
  ('admin', 'students.create_from_sheet'),
  ('center_supervisor', 'students.create_from_sheet'),
  ('general_supervisor', 'students.create_from_sheet'),
  ('hifz_supervisor', 'students.create_from_sheet'),
  ('secretary', 'students.create_from_sheet'),
  ('teacher', 'students.create_from_sheet'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('academy_director', 'students.create_from_sheet', 'global', null, null, null),
  ('admin', 'students.create_from_sheet', 'global', null, null, null),
  ('center_supervisor', 'students.create_from_sheet', 'center', null, null, null),
  ('general_supervisor', 'students.create_from_sheet', 'global', null, null, null),
  ('hifz_supervisor', 'students.create_from_sheet', 'global', 'hifz', null, null),
  ('secretary', 'students.create_from_sheet', 'global', null, null, null),
  ('teacher', 'students.create_from_sheet', 'circle', null, null, null);
