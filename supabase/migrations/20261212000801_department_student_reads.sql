-- Department dashboards count many students in the same centers and circles.
-- Evaluate shared permissions once per scope, preserving has_student_perm_for semantics.
create function private.department_student_ids(p_perm text)
returns setof uuid language sql stable security definer set search_path = '' as $$
  with actor as materialized (
    select auth.uid() as id, auth.jwt()->>'aal' as aal
  ), access as materialized (
    select a.*, private.actor_ok(a.id) and not private.perm_is_sensitive(p_perm) as ordinary,
      private.actor_scope_allows(a.id,'teacher',p_perm,'circle') as teacher,
      private.actor_scope_allows(a.id,'student',p_perm,'self') as self_scope,
      private.actor_scope_allows(a.id,'guardian',p_perm,'children') as children,
      private.dept_has(a.id,p_perm,a.aal) as creator
    from actor a where private.has_dept_role(a.id)
  ), home_centers as materialized (
    select c.id from public.centers c cross join access a
    where private.has_permission_for(a.id,p_perm,c.id,a.aal)
  ), department_scopes as materialized (
    select s.* from (select distinct center_id,type from public.circles) s cross join access a
    where private.has_permission_for(a.id,p_perm,s.center_id,a.aal,s.type)
  ), teaching as materialized (
    select distinct ct.circle_id from public.circle_teachers ct join access a on ct.user_id=a.id
    where a.ordinary and a.teacher and private.teaches_circle_for(a.id,ct.circle_id)
  )
  select s.id from public.students s cross join access a
  where s.home_center_id in (select id from home_centers)
    or (s.home_center_id is null and private.has_permission_for(a.id,p_perm,null,a.aal))
    or (s.created_by=a.id and a.creator)
    or (a.ordinary and a.self_scope and s.profile_id=a.id)
    or (a.ordinary and a.children and s.id in (select g.student_id from public.guardian_students g where g.guardian_id=a.id))
    or s.id in (select e.student_id from public.enrollments e where e.status='active' and e.circle_id in (select circle_id from teaching))
    or s.id in (select e.student_id from public.enrollments e join public.circles c on c.id=e.circle_id
                join department_scopes d on d.center_id=c.center_id and d.type=c.type);
$$;
revoke all on function private.department_student_ids(text) from public,anon;
grant execute on function private.department_student_ids(text) to authenticated;
alter policy students_select on public.students using (
  (id is not null and (select private.has_permission('students.read',null)))
  or case when (select private.has_dept_role(auth.uid()))
    then id in (select private.department_student_ids('students.read'))
    else private.has_student_perm('students.read',id) end
);
alter policy student_progress_select on public.student_progress using (
  (student_id is not null and (select private.has_permission('recitation.read',null)))
  or case when (select private.has_dept_role(auth.uid()))
    then student_id in (select private.department_student_ids('recitation.read'))
    else private.has_student_perm('recitation.read',student_id) end
);
alter policy student_work_select on public.student_work using (
  (student_id is not null and (select private.has_permission('recitation.read',null)))
  or case when (select private.has_dept_role(auth.uid()))
    then student_id in (select private.department_student_ids('recitation.read'))
    else private.has_student_perm('recitation.read',student_id) end
);
alter policy student_attendance_select on public.student_attendance using (
  (student_id is not null and (select private.has_permission('attendance.read',null)))
  or case when (select private.has_dept_role(auth.uid()))
    then student_id in (select private.department_student_ids('attendance.read'))
    else private.has_student_perm('attendance.read',student_id) end
);
