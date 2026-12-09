-- A grant covering every center satisfies the existing per-center check.
-- Keep the row-specific predicates for scoped grants and family visibility.
alter policy centers_select on public.centers using (
  (select private.has_permission('centers.read', null))
  or private.has_permission('centers.read', id)
  or private.can_see_center_via_student(id)
);
alter policy circles_select on public.circles using (
  (select private.has_permission('circles.read', null))
  or private.has_circle_perm('circles.read', id)
);
alter policy circle_teachers_select on public.circle_teachers using (
  (circle_id is not null and (select private.has_permission('circles.read', null)))
  or private.has_circle_perm('circles.read', circle_id)
);
alter policy center_memberships_select on public.center_memberships using (
  (select private.current_user_active() and private.has_permission('staff.read', null))
  or (user_id = (select auth.uid()) and private.current_user_enabled())
  or (private.current_user_active() and (
    private.has_permission('staff.read', center_id) or private.dept_staff_access(user_id, 'staff.read')
  ))
);
alter policy monthly_reports_select on public.monthly_reports using (
  (select private.has_permission('circles.manage', null))
  or private.has_circle_perm('recitation.write', circle_id)
  or private.has_permission('circles.manage', center_id)
);
-- The immediately enforced foreign key guarantees a report exists for a
-- non-null report_id. Its global manager can read both the report and its rows.
alter policy monthly_report_rows_select on public.monthly_report_rows using (
  (report_id is not null and (select private.has_permission('circles.manage', null)))
  or report_id in (
    select r.id from public.monthly_reports r
    where private.has_circle_perm('recitation.write', r.circle_id)
       or private.has_permission('circles.manage', r.center_id)
  )
);
