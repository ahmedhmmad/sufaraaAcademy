-- الخطة 112: عدّ الطلاب لرئيس القسم (مشرف الدورات/التحفيظ) كان يفحص الصلاحية صفاً بصف (4.1 ث على الإنتاج، والمهلة 8 ث).
-- مجموعة الطلاب المرئيين له تُحسب هنا مرة لكل استعلام (InitPlan) مطابقةً لفرع «رئيس القسم» في has_student_perm_for.
-- تعيد null (= المسار القديم كما هو) لكل من له مسار وصول آخر قد يوسّع الرؤية.
create function private.dept_student_scope(p_perm text) returns uuid[]
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_aal text := (select auth.jwt() ->> 'aal');
  v_types text[];
  v_ids uuid[];
begin
  if v_actor is null or not private.has_dept_role(v_actor) then return null; end if;
  if exists (select 1 from public.user_global_roles r
             where r.user_id = v_actor and r.role not in ('hifz_supervisor', 'courses_supervisor'))
     or exists (select 1 from public.center_memberships m where m.user_id = v_actor)
     or exists (select 1 from public.user_permission_grants g where g.user_id = v_actor)
     or exists (select 1 from public.students s where s.profile_id = v_actor)
     or exists (select 1 from public.guardian_students g where g.guardian_id = v_actor)
     -- صلاحية غير مقيّدة بنوع تُمنح على كل الطلاب عبر الفرع العام للسياسة
     or private.has_permission_for(v_actor, p_perm, null, v_aal)
  then return null; end if;

  -- أنواع الحلقات التي يملك عليها الصلاحية (كما في dept_has، نوعاً نوعاً)
  select coalesce(array_agg(t.type), '{}') into v_types
  from (values ('hifz'), ('course')) as t(type)
  where private.has_permission_for(v_actor, p_perm, null, v_aal, t.type);

  select coalesce(array_agg(distinct q.id), '{}') into v_ids from (
    select e.student_id as id
    from public.enrollments e join public.circles c on c.id = e.circle_id
    where c.type = any (v_types)
    union
    select s.id from public.students s where s.created_by = v_actor and cardinality(v_types) > 0
  ) q;
  return v_ids;
end $$;
revoke all on function private.dept_student_scope(text) from public, anon;
grant execute on function private.dept_student_scope(text) to authenticated, service_role;

alter policy students_select on public.students using (
  (select private.has_permission('students.read', null))
  or id = any (coalesce((select private.dept_student_scope('students.read')), '{}'::uuid[]))
  or case when (select private.dept_student_scope('students.read')) is null
          then private.has_student_perm('students.read', id) else false end
);
