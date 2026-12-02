-- منح لاحقة لصلاحيات قائمة (D243)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('enrollments.state', 'enrollments', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('academy_director', 'enrollments.state'),
  ('admin', 'enrollments.state'),
  ('center_supervisor', 'enrollments.state'),
  ('courses_supervisor', 'enrollments.state'),
  ('general_supervisor', 'enrollments.state'),
  ('hifz_supervisor', 'enrollments.state'),
  ('secretary', 'enrollments.state'),
  ('teacher', 'enrollments.state'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('academy_director', 'enrollments.state', 'global', null, null, null),
  ('admin', 'enrollments.state', 'global', null, null, null),
  ('center_supervisor', 'enrollments.state', 'center', null, null, null),
  ('courses_supervisor', 'enrollments.state', 'global', 'course', null, null),
  ('general_supervisor', 'enrollments.state', 'global', null, null, null),
  ('hifz_supervisor', 'enrollments.state', 'global', 'hifz', null, null),
  ('secretary', 'enrollments.state', 'global', null, null, null),
  ('teacher', 'enrollments.state', 'circle', null, null, null);
