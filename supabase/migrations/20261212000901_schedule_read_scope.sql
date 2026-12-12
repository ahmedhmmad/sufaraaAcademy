-- Read scope for a schedule listing. Group the center/type permission checks
-- and retain the teacher, student and guardian branches of has_circle_perm_for.
create function private.readable_schedule_circles()
returns setof uuid language sql stable security definer set search_path = '' as $$
  with actor as materialized (
    select auth.uid() as id, auth.jwt()->>'aal' as aal
  ), rights as materialized (
    select a.*, private.actor_ok(a.id) and not private.perm_is_sensitive('circles.read') as ordinary,
      private.actor_scope_allows(a.id,'teacher','circles.read','circle') as teacher,
      private.actor_scope_allows(a.id,'student','circles.read','self') as self_scope,
      private.actor_scope_allows(a.id,'guardian','circles.read','children') as children
    from actor a
  ), scopes as materialized (
    select s.* from (select distinct center_id,type from public.circles) s cross join actor a
    where private.has_permission_for(a.id,'circles.read',s.center_id,a.aal,s.type)
  )
  select c.id from public.circles c join scopes s on s.center_id=c.center_id and s.type=c.type
  union
  select ct.circle_id from public.circle_teachers ct join rights r on ct.user_id=r.id
    where r.ordinary and r.teacher and private.teaches_circle_for(r.id,ct.circle_id)
  union
  select e.circle_id from public.enrollments e join public.students s on s.id=e.student_id
    join rights r on r.id=s.profile_id where e.status='active' and r.ordinary and r.self_scope
  union
  select e.circle_id from public.enrollments e join public.guardian_students g on g.student_id=e.student_id
    join rights r on r.id=g.guardian_id where e.status='active' and r.ordinary and r.children;
$$;
revoke all on function private.readable_schedule_circles() from public,anon;
grant execute on function private.readable_schedule_circles() to authenticated;
alter policy circle_schedule_slots_select on public.circle_schedule_slots using (
  circle_id in (select private.readable_schedule_circles())
);
