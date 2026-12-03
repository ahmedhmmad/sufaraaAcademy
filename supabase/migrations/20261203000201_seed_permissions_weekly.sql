-- منح لاحقة لصلاحيات قائمة (D245)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('circles.recording_mode', 'circles', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('academy_director', 'circles.recording_mode'),
  ('admin', 'circles.recording_mode'),
  ('courses_supervisor', 'circles.recording_mode'),
  ('general_supervisor', 'circles.recording_mode'),
  ('hifz_supervisor', 'circles.recording_mode'),
  ('secretary', 'circles.recording_mode'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('academy_director', 'circles.recording_mode', 'global', null, null, null),
  ('admin', 'circles.recording_mode', 'global', null, null, null),
  ('courses_supervisor', 'circles.recording_mode', 'global', 'course', null, null),
  ('general_supervisor', 'circles.recording_mode', 'global', null, null, null),
  ('hifz_supervisor', 'circles.recording_mode', 'global', 'hifz', null, null),
  ('secretary', 'circles.recording_mode', 'global', null, null, null);
