create or replace function private.small_teacher_roster_ids() returns uuid[]
language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  ids uuid[];
begin
  if actor is null or private.has_permission('students.read', null)
     or private.has_dept_role(actor)
     or exists (select 1 from public.centers c where private.has_permission('students.read', c.id))
     or exists (select 1 from public.students s where s.profile_id = actor)
     or exists (select 1 from public.guardian_students g where g.guardian_id = actor) then
    return null;
  end if;

  -- The other ways of reading a student took the unrestricted-query fallback
  -- above. Apply the teacher branch of has_student_perm_for to the set:
  -- caller scope once, current assignment per circle, and active enrollment.
  with taught as materialized (
    select distinct ct.circle_id from public.circle_teachers ct
    where ct.user_id = actor and private.teaches_circle_for(actor, ct.circle_id)
  )
  select array(select distinct e.student_id from taught t
    join public.enrollments e on e.circle_id = t.circle_id
    where e.status = 'active' limit 101) into ids;
  if cardinality(ids) > 100 then return null; end if;
  if (private.actor_ok(actor) and not private.perm_is_sensitive('students.read')
      and private.role_scope_allows('teacher', 'students.read', 'circle')) is not true then
    return array[]::uuid[];
  end if;
  return ids;
end $$;
