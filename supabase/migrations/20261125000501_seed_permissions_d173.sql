-- منح لاحقة لصلاحيات قائمة (D173)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('students.edit', 'students', false),
  ('students.edit_progress', 'students', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('academy_director', 'students.edit_progress'),
  ('accountant', 'students.edit_progress'),
  ('admin', 'students.edit_progress'),
  ('center_supervisor', 'students.edit_progress'),
  ('courses_supervisor', 'students.edit_progress'),
  ('general_supervisor', 'students.edit_progress'),
  ('hifz_supervisor', 'students.edit_progress'),
  ('secretary', 'students.edit_progress'),
  ('teacher', 'students.edit_progress'),
  ('academy_director', 'students.edit'),
  ('accountant', 'students.edit'),
  ('admin', 'students.edit'),
  ('center_supervisor', 'students.edit'),
  ('courses_supervisor', 'students.edit'),
  ('general_supervisor', 'students.edit'),
  ('hifz_supervisor', 'students.edit'),
  ('secretary', 'students.edit'),
  ('teacher', 'students.edit'),
  ('accountant', 'students.read_pii'),
  ('courses_supervisor', 'students.read_pii'),
  ('hifz_supervisor', 'students.read_pii'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('academy_director', 'students.edit_progress', 'global', null, null, null),
  ('accountant', 'students.edit_progress', 'global', null, null, null),
  ('admin', 'students.edit_progress', 'global', null, null, null),
  ('center_supervisor', 'students.edit_progress', 'center', null, null, null),
  ('courses_supervisor', 'students.edit_progress', 'global', 'course', null, null),
  ('general_supervisor', 'students.edit_progress', 'global', null, null, null),
  ('hifz_supervisor', 'students.edit_progress', 'global', 'hifz', null, null),
  ('secretary', 'students.edit_progress', 'global', null, null, null),
  ('teacher', 'students.edit_progress', 'circle', null, null, null),
  ('academy_director', 'students.edit', 'global', null, null, null),
  ('accountant', 'students.edit', 'global', null, null, null),
  ('admin', 'students.edit', 'global', null, null, null),
  ('center_supervisor', 'students.edit', 'center', null, null, null),
  ('courses_supervisor', 'students.edit', 'global', 'course', null, null),
  ('general_supervisor', 'students.edit', 'global', null, null, null),
  ('hifz_supervisor', 'students.edit', 'global', 'hifz', null, null),
  ('secretary', 'students.edit', 'global', null, null, null),
  ('teacher', 'students.edit', 'circle', null, null, null),
  ('accountant', 'students.read_pii', 'global', null, null, null),
  ('courses_supervisor', 'students.read_pii', 'global', 'course', null, null),
  ('hifz_supervisor', 'students.read_pii', 'global', 'hifz', null, null);
