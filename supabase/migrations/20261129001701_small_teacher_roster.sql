-- Return a complete id filter only when the caller's student access comes
-- exclusively from teaching circles. NULL keeps the ordinary RLS query.
create function private.small_teacher_roster_ids() returns uuid[]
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

  select array(select distinct e.student_id
    from public.circle_teachers ct
    join public.enrollments e on e.circle_id = ct.circle_id and e.status = 'active'
    where ct.user_id = actor and private.teaches_circle_for(actor, ct.circle_id)
    limit 101) into ids;
  if cardinality(ids) > 100 then return null; end if;
  return array(select id from unnest(ids) id where private.has_student_perm('students.read', id));
end $$;

create function public.small_teacher_roster_ids() returns uuid[]
language sql stable security invoker set search_path = '' as $$ select private.small_teacher_roster_ids() $$;
revoke all on function private.small_teacher_roster_ids(), public.small_teacher_roster_ids() from public, anon;
grant execute on function private.small_teacher_roster_ids(), public.small_teacher_roster_ids() to authenticated;
