-- منح لاحقة لصلاحيات قائمة (D141)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('activities.approve', 'activities', false),
  ('activities.propose', 'activities', false),
  ('activities.read', 'activities', false);

-- المنحة اللاحقة تحل محل أي صف سابق للدور نفسه (مثل نطاق مشروط أصبح كاملاً)
delete from public.role_permissions where (role, permission) in (
  ('center_supervisor', 'activities.approve'),
  ('center_supervisor', 'activities.propose'),
  ('teacher', 'activities.propose'),
  ('admin', 'activities.read'),
  ('center_supervisor', 'activities.read'),
  ('courses_supervisor', 'activities.read'),
  ('general_supervisor', 'activities.read'),
  ('hifz_supervisor', 'activities.read'),
  ('secretary', 'activities.read'),
  ('teacher', 'activities.read'));

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('center_supervisor', 'activities.approve', 'center', null, null, null),
  ('center_supervisor', 'activities.propose', 'center', null, null, null),
  ('teacher', 'activities.propose', 'circle', null, null, null),
  ('admin', 'activities.read', 'global', null, null, null),
  ('center_supervisor', 'activities.read', 'center', null, null, null),
  ('courses_supervisor', 'activities.read', 'global', 'course', null, null),
  ('general_supervisor', 'activities.read', 'global', null, null, null),
  ('hifz_supervisor', 'activities.read', 'global', 'hifz', null, null),
  ('secretary', 'activities.read', 'global', null, null, null),
  ('teacher', 'activities.read', 'circle', null, null, null);
