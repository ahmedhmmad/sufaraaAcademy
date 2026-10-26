-- كتالوج الصلاحيات وصلاحيات الأدوار الافتراضية (المرحلة 3)
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: docs/spec/permissions.yaml ***
-- التوليد: node scripts/gen-permissions.mjs

insert into public.permissions (code, module, sensitive) values
  ('juz.confirm_completion', 'juz', false),
  ('teacher_attendance.correct', 'teacher_attendance', true),
  ('teacher_attendance.read', 'teacher_attendance', false),
  ('teacher_attendance.record', 'teacher_attendance', false),
  ('work.close_day', 'work', true),
  ('work.correct_closed_day', 'work', true),
  ('work.record_past_day', 'work', true);

insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting) values
  ('admin', 'juz.confirm_completion', 'global', null, null, null),
  ('center_supervisor', 'juz.confirm_completion', 'center', null, null, null),
  ('hifz_supervisor', 'juz.confirm_completion', 'global', null, null, null),
  ('teacher', 'juz.confirm_completion', 'circle', null, null, null),
  ('admin', 'teacher_attendance.correct', 'global', null, null, null),
  ('general_supervisor', 'teacher_attendance.correct', 'global', null, null, null),
  ('admin', 'teacher_attendance.read', 'global', null, null, null),
  ('center_supervisor', 'teacher_attendance.read', 'center', null, null, null),
  ('courses_supervisor', 'teacher_attendance.read', 'global', null, null, null),
  ('general_supervisor', 'teacher_attendance.read', 'global', null, null, null),
  ('hifz_supervisor', 'teacher_attendance.read', 'global', null, null, null),
  ('secretary', 'teacher_attendance.read', 'global', null, null, null),
  ('teacher', 'teacher_attendance.read', 'self', null, null, null),
  ('teacher', 'teacher_attendance.record', 'self', null, null, null),
  ('admin', 'work.close_day', 'global', null, null, null),
  ('general_supervisor', 'work.close_day', 'global', null, null, null),
  ('admin', 'work.correct_closed_day', 'global', null, null, null),
  ('general_supervisor', 'work.correct_closed_day', 'global', null, null, null),
  ('admin', 'work.record_past_day', 'global', null, null, null),
  ('general_supervisor', 'work.record_past_day', 'global', null, null, null);
