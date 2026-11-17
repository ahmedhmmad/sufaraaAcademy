-- منح لاحقة لصلاحيات قائمة (D110)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('requests.approve:department', 'requests', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('courses_supervisor', 'attendance.read'),
  ('hifz_supervisor', 'attendance.read'),
  ('courses_supervisor', 'circles.read'),
  ('hifz_supervisor', 'circles.read'),
  ('courses_supervisor', 'guardians.link'),
  ('hifz_supervisor', 'guardians.link'),
  ('hifz_supervisor', 'plans.read'),
  ('courses_supervisor', 'recitation.read'),
  ('hifz_supervisor', 'recitation.read'),
  ('courses_supervisor', 'requests.approve:department'),
  ('hifz_supervisor', 'requests.approve:department'),
  ('courses_supervisor', 'staff.manage'),
  ('hifz_supervisor', 'staff.manage'),
  ('courses_supervisor', 'staff.read'),
  ('hifz_supervisor', 'staff.read'),
  ('courses_supervisor', 'students.manage'),
  ('hifz_supervisor', 'students.manage'),
  ('courses_supervisor', 'students.read'),
  ('hifz_supervisor', 'students.read'),
  ('courses_supervisor', 'users.create_guardian'),
  ('hifz_supervisor', 'users.create_guardian'),
  ('courses_supervisor', 'users.create_staff'),
  ('hifz_supervisor', 'users.create_staff'),
  ('courses_supervisor', 'users.create_student'),
  ('hifz_supervisor', 'users.create_student'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('courses_supervisor', 'attendance.read', 'global', 'course', null, null),
  ('hifz_supervisor', 'attendance.read', 'global', 'hifz', null, null),
  ('courses_supervisor', 'circles.read', 'global', 'course', null, null),
  ('hifz_supervisor', 'circles.read', 'global', 'hifz', null, null),
  ('courses_supervisor', 'guardians.link', 'global', null, null, null),
  ('hifz_supervisor', 'guardians.link', 'global', null, null, null),
  ('hifz_supervisor', 'plans.read', 'global', 'hifz', null, null),
  ('courses_supervisor', 'recitation.read', 'global', 'course', null, null),
  ('hifz_supervisor', 'recitation.read', 'global', 'hifz', null, null),
  ('courses_supervisor', 'requests.approve:department', 'global', 'course', null, null),
  ('hifz_supervisor', 'requests.approve:department', 'global', 'hifz', null, null),
  ('courses_supervisor', 'staff.manage', 'global', 'course', null, null),
  ('hifz_supervisor', 'staff.manage', 'global', 'hifz', null, null),
  ('courses_supervisor', 'staff.read', 'global', 'course', null, null),
  ('hifz_supervisor', 'staff.read', 'global', 'hifz', null, null),
  ('courses_supervisor', 'students.manage', 'global', 'course', null, null),
  ('hifz_supervisor', 'students.manage', 'global', 'hifz', null, null),
  ('courses_supervisor', 'students.read', 'global', 'course', null, null),
  ('hifz_supervisor', 'students.read', 'global', 'hifz', null, null),
  ('courses_supervisor', 'users.create_guardian', 'global', null, null, null),
  ('hifz_supervisor', 'users.create_guardian', 'global', null, null, null),
  ('courses_supervisor', 'users.create_staff', 'global', null, null, null),
  ('hifz_supervisor', 'users.create_staff', 'global', null, null, null),
  ('courses_supervisor', 'users.create_student', 'global', null, null, null),
  ('hifz_supervisor', 'users.create_student', 'global', null, null, null);
