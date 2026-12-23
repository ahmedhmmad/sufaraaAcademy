-- بطء صفحات المشرفين (/exams وغيرها): كانت سياسات القراءة تفحص الصلاحية لكل صف على حدة.
-- تُحسب هنا مجموعة المقروء مرة واحدة في الاستعلام، بالقواعد نفسها حرفياً:
--   readable_student_ids  = has_student_perm
--   readable_profile_ids  = can_see_profile (عدا فرعي «نفسه» و«staff.read العامة» فهما في السياسة)
create function private.readable_student_ids(p_perm text)
returns setof uuid language sql stable security definer set search_path = '' as $$
  with actor as materialized (
    select auth.uid() as id, auth.jwt()->>'aal' as aal
  ), access as materialized (
    select a.*, private.actor_ok(a.id) and not private.perm_is_sensitive(p_perm) as ordinary,
      private.actor_scope_allows(a.id,'teacher',p_perm,'circle') as teacher,
      private.actor_scope_allows(a.id,'student',p_perm,'self') as self_scope,
      private.actor_scope_allows(a.id,'guardian',p_perm,'children') as children,
      private.has_permission_for(a.id,p_perm,null,a.aal) as everywhere,
      private.has_dept_role(a.id) as dept,
      private.has_dept_role(a.id) and private.dept_has(a.id,p_perm,a.aal) as creator
    from actor a
  ), home_centers as materialized (
    select c.id from public.centers c cross join access a
    where private.has_permission_for(a.id,p_perm,c.id,a.aal)
  ), department_scopes as materialized (
    select s.* from (select distinct center_id,type from public.circles) s cross join access a
    where a.dept and private.has_permission_for(a.id,p_perm,s.center_id,a.aal,s.type)
  ), teaching as materialized (
    select distinct ct.circle_id from public.circle_teachers ct join access a on ct.user_id=a.id
    where a.ordinary and a.teacher and private.teaches_circle_for(a.id,ct.circle_id)
  )
  select s.id from public.students s cross join access a
  where s.home_center_id in (select id from home_centers)
    or (s.home_center_id is null and a.everywhere)
    or (s.created_by=a.id and a.creator)
    or (a.ordinary and a.self_scope and s.profile_id=a.id)
    or (a.ordinary and a.children and s.id in (select g.student_id from public.guardian_students g where g.guardian_id=a.id))
    or s.id in (select e.student_id from public.enrollments e where e.status='active' and e.circle_id in (select circle_id from teaching))
    or s.id in (select e.student_id from public.enrollments e join public.circles c on c.id=e.circle_id
                join department_scopes d on d.center_id=c.center_id and d.type=c.type);
$$;
revoke all on function private.readable_student_ids(text) from public,anon;
grant execute on function private.readable_student_ids(text) to authenticated;

create function private.readable_profile_ids()
returns setof uuid language sql stable security definer set search_path = '' as $$
  with access as materialized (
    select auth.uid() as id, auth.jwt()->>'aal' as aal, private.has_dept_role(auth.uid()) as dept
    where private.current_user_active()
  ), readable as materialized (
    select r.id from access cross join lateral private.readable_student_ids('students.read') r(id)
  ), staff_centers as materialized (
    select c.id from public.centers c cross join access a
    where private.has_permission_for(a.id,'staff.read',c.id,a.aal)
  ), staff_scopes as materialized (
    select s.* from (select distinct center_id,type from public.circles) s cross join access a
    where a.dept and private.has_permission_for(a.id,'staff.read',s.center_id,a.aal,s.type)
  )
  select s.profile_id from public.students s join readable r on r.id=s.id where s.profile_id is not null
  union
  select g.guardian_id from public.guardian_students g join readable r on r.id=g.student_id
  union
  select m.user_id from public.center_memberships m join staff_centers c on c.id=m.center_id where m.active
  union
  select ct.user_id from access cross join lateral private.readable_schedule_circles() rc(id)
    join public.circle_teachers ct on ct.circle_id=rc.id where ct.valid_to is null
  union
  select ct.user_id from public.circle_teachers ct join public.circles c on c.id=ct.circle_id
    join staff_scopes d on d.center_id=c.center_id and d.type=c.type where ct.valid_to is null
  union
  select x.id from public.profiles x join access a on x.created_by=a.id
    where a.dept and private.dept_has(a.id,'staff.read',a.aal);
$$;
revoke all on function private.readable_profile_ids() from public,anon;
grant execute on function private.readable_profile_ids() to authenticated;

create function private.readable_student_center_ids()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select distinct s.home_center_id from public.students s
  where s.home_center_id is not null and s.id in (select private.readable_student_ids('students.read'));
$$;
revoke all on function private.readable_student_center_ids() from public,anon;
grant execute on function private.readable_student_center_ids() to authenticated;

alter policy students_select on public.students using (
  (id is not null and (select private.has_permission('students.read',null)))
  or id in (select private.readable_student_ids('students.read'))
);
alter policy profiles_select on public.profiles using (
  (select private.current_user_active() and private.has_permission('staff.read',null))
  or (id = (select auth.uid()) and (select private.current_user_enabled()))
  or id in (select private.readable_profile_ids())
);
alter policy centers_select on public.centers using (
  (select private.has_permission('centers.read',null))
  or private.has_permission('centers.read',id)
  or id in (select private.readable_student_center_ids())
);
