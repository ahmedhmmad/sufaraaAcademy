-- كتالوج الصلاحيات وصلاحيات الأدوار الافتراضية (المرحلة 4)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('course_grades.read', 'course_grades', false),
  ('course_results.read', 'course_results', false),
  ('exam_results.import', 'exam_results', true);

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'course_grades.read', 'global', null, null, null),
  ('center_supervisor', 'course_grades.read', 'center', null, null, null),
  ('courses_supervisor', 'course_grades.read', 'global', null, null, null),
  ('general_supervisor', 'course_grades.read', 'global', null, null, null),
  ('teacher', 'course_grades.read', 'circle', null, null, null),
  ('admin', 'course_results.read', 'global', null, null, null),
  ('center_supervisor', 'course_results.read', 'center', null, null, null),
  ('courses_supervisor', 'course_results.read', 'global', null, null, null),
  ('general_supervisor', 'course_results.read', 'global', null, null, null),
  ('guardian', 'course_results.read', 'children', null, 'approved', null),
  ('hifz_supervisor', 'course_results.read', 'global', null, null, null),
  ('secretary', 'course_results.read', 'global', null, null, null),
  ('student', 'course_results.read', 'self', null, 'approved', null),
  ('teacher', 'course_results.read', 'circle', null, null, null),
  ('admin', 'exam_results.import', 'global', null, null, null),
  ('courses_supervisor', 'exam_results.import', 'global', 'course', null, null),
  ('hifz_supervisor', 'exam_results.import', 'global', 'hifz', null, null);
