-- These uncorrelated branches are already sufficient conditions in the
-- per-row helpers. PostgreSQL can evaluate them once per statement.
alter policy profiles_select on public.profiles using (
  (select private.current_user_active() and private.has_permission('staff.read', null))
  or private.can_see_profile(id)
);

-- Each non-null student_id references an existing student. A global grant
-- satisfies has_student_perm_for regardless of that student's home center.
alter policy student_work_select on public.student_work using (
  (student_id is not null and (select private.has_permission('recitation.read', null)))
  or private.has_student_perm('recitation.read', student_id)
);
alter policy student_progress_select on public.student_progress using (
  (student_id is not null and (select private.has_permission('recitation.read', null)))
  or private.has_student_perm('recitation.read', student_id)
);
alter policy student_attendance_select on public.student_attendance using (
  (student_id is not null and (select private.has_permission('attendance.read', null)))
  or private.has_student_perm('attendance.read', student_id)
);
