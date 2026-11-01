-- منح لاحقة لصلاحيات قائمة (D93)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('certificates.approve', 'certificates', true),
  ('certificates.request', 'certificates', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('admin', 'certificates.approve'),
  ('general_supervisor', 'certificates.approve'),
  ('secretary', 'certificates.approve'),
  ('admin', 'certificates.request'),
  ('center_supervisor', 'certificates.request'),
  ('courses_supervisor', 'certificates.request'),
  ('general_supervisor', 'certificates.request'),
  ('hifz_supervisor', 'certificates.request'),
  ('secretary', 'certificates.request'),
  ('center_supervisor', 'exams.approve'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'certificates.approve', 'global', null, null, null),
  ('general_supervisor', 'certificates.approve', 'global', null, null, null),
  ('secretary', 'certificates.approve', 'global', null, null, null),
  ('admin', 'certificates.request', 'global', null, null, null),
  ('center_supervisor', 'certificates.request', 'center', null, null, null),
  ('courses_supervisor', 'certificates.request', 'global', null, null, null),
  ('general_supervisor', 'certificates.request', 'global', null, null, null),
  ('hifz_supervisor', 'certificates.request', 'global', null, null, null),
  ('secretary', 'certificates.request', 'global', null, null, null),
  ('center_supervisor', 'exams.approve', 'center', null, null, null);
