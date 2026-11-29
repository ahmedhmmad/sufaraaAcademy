-- Short-circuit common teacher reads before checking administrative permissions.
create or replace function private.has_student_perm_for(p_actor uuid, p_perm text, p_student uuid, p_aal text default null)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.students s
    where s.id = p_student and (
      (private.actor_ok(p_actor) and not private.perm_is_sensitive(p_perm) and (
        (private.role_scope_allows('teacher', p_perm, 'circle') and exists (
              select 1 from public.enrollments e
              where e.student_id = s.id and e.status = 'active' and private.teaches_circle_for(p_actor, e.circle_id)))
        or (private.role_scope_allows('student', p_perm, 'self') and s.profile_id = p_actor)
        or (private.role_scope_allows('guardian', p_perm, 'children') and exists (
              select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = p_actor))
      ))
      or private.has_permission_for(p_actor, p_perm, s.home_center_id, p_aal)
      or (private.has_dept_role(p_actor) and (
        exists (select 1 from public.enrollments e join public.circles c on c.id = e.circle_id
                where e.student_id = s.id and private.has_permission_for(p_actor, p_perm, c.center_id, p_aal, c.type))
        or (s.created_by = p_actor and private.dept_has(p_actor, p_perm, p_aal))))
    )
  )
$$;

create or replace function private.can_see_profile(p uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select (p = (select auth.uid()) and private.current_user_enabled())
  or (private.current_user_active() and (
    exists (select 1 from public.students s where s.profile_id = p and private.has_student_perm('students.read', s.id))
    or private.has_permission('staff.read', null)
    or private.shares_center_with(p, 'staff.read')
    or exists (select 1 from public.guardian_students g where g.guardian_id = p and private.has_student_perm('students.read', g.student_id))
    or exists (select 1 from public.circle_teachers ct
               where ct.user_id = p and ct.valid_to is null and private.has_circle_perm('circles.read', ct.circle_id))
    or private.dept_staff_access(p, 'staff.read')
  ))
$$;
