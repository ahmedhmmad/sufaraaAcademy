-- 11: صلاحيات النطاق للهيكل الإداري (spec/04 §2 و §3): O (حلقاتي) و S (نفسي) و K (أبنائي)، وسياسات RLS
-- للجداول الجديدة، وتوسيع مراكز المستخدم لتشمل الطلاب وأولياء الأمور (يعالج القيد L1 في spec/12).

-- التدقيق: معرف الكيان لجداول بلا عمود id (guardian_students، circle_teachers) ومركز الطالب
create or replace function private.audit_row() returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  v_old jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_new jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_changed text[];
  v_center uuid;
begin
  if tg_op = 'UPDATE' then
    select coalesce(array_agg(k order by k), '{}') into v_changed
    from jsonb_object_keys(v_new) as k
    where (v_old -> k) is distinct from (v_new -> k)
      and k not in ('version', 'updated_at', 'updated_by');
    if cardinality(v_changed) = 0 then
      return new;
    end if;
  else
    select coalesce(array_agg(k order by k), '{}') into v_changed from jsonb_object_keys(v_row) as k;
  end if;

  v_center := case
    when tg_table_name = 'centers' then (v_row ->> 'id')::uuid
    else nullif(coalesce(v_row ->> 'center_id', v_row ->> 'home_center_id'), '')::uuid
  end;

  perform audit.log(
    lower(tg_op), tg_table_name,
    coalesce(v_row ->> 'id',
             nullif(concat_ws(':', v_row ->> 'user_id', v_row ->> 'role', v_row ->> 'permission',
                              v_row ->> 'guardian_id', v_row ->> 'student_id'), '')),
    v_center, v_changed, jsonb_build_object('table', tg_table_name));
  return coalesce(new, old);
end
$$;

-- ---------------------------------------------------------------- أدوات مساعدة
create function private.actor_ok(p_actor uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.profiles where id = p_actor and active and not must_change_password) $$;

create function private.role_scope_allows(p_role text, p_perm text, p_scope text) returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.role_permissions where role = p_role and permission = p_perm and scope = p_scope) $$;

create function private.perm_is_sensitive(p_perm text) returns boolean
language sql stable security definer set search_path = ''
as $$ select coalesce((select sensitive from public.permissions where code = p_perm), true) $$;

-- هل يدرّس الفاعل هذه الحلقة الآن (تكليف ساري + عضوية معلم نشطة في مركزها)؟
create function private.teaches_circle_for(p_actor uuid, p_circle uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1
    from public.circle_teachers ct
    join public.circles c on c.id = ct.circle_id
    join public.center_memberships m on m.user_id = ct.user_id and m.center_id = c.center_id and m.role = 'teacher' and m.active
    where ct.circle_id = p_circle and ct.user_id = p_actor
      and ct.valid_from <= current_date and (ct.valid_to is null or ct.valid_to >= current_date)
      and c.active)
$$;

-- صلاحية على حلقة: المركز (مع مؤهل نوع الحلقة h/c)، أو المعلم (O)، أو طالب مسجَّل فيها (S)، أو ولي أمر طالب مسجَّل (K)
create function private.has_circle_perm_for(p_actor uuid, p_perm text, p_circle uuid, p_aal text default null)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.circles c
    where c.id = p_circle and (
      private.has_permission_for(p_actor, p_perm, c.center_id, p_aal, c.type)
      or (private.actor_ok(p_actor) and not private.perm_is_sensitive(p_perm) and (
        (private.role_scope_allows('teacher', p_perm, 'circle') and private.teaches_circle_for(p_actor, c.id))
        or (private.role_scope_allows('student', p_perm, 'self') and exists (
              select 1 from public.enrollments e join public.students s on s.id = e.student_id
              where e.circle_id = c.id and e.status = 'active' and s.profile_id = p_actor))
        or (private.role_scope_allows('guardian', p_perm, 'children') and exists (
              select 1 from public.enrollments e join public.guardian_students g on g.student_id = e.student_id
              where e.circle_id = c.id and e.status = 'active' and g.guardian_id = p_actor))
      )))
  )
$$;

-- صلاحية على طالب: مركزه الأساسي، أو معلم إحدى حلقاته (O)، أو هو نفسه (S)، أو ولي أمره (K)
create function private.has_student_perm_for(p_actor uuid, p_perm text, p_student uuid, p_aal text default null)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.students s
    where s.id = p_student and (
      private.has_permission_for(p_actor, p_perm, s.home_center_id, p_aal)
      or (private.actor_ok(p_actor) and not private.perm_is_sensitive(p_perm) and (
        (private.role_scope_allows('teacher', p_perm, 'circle') and exists (
              select 1 from public.enrollments e
              where e.student_id = s.id and e.status = 'active' and private.teaches_circle_for(p_actor, e.circle_id)))
        or (private.role_scope_allows('student', p_perm, 'self') and s.profile_id = p_actor)
        or (private.role_scope_allows('guardian', p_perm, 'children') and exists (
              select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = p_actor))
      )))
  )
$$;

-- النسخ التي تقرأ الفاعل ومستوى المصادقة من الجلسة (لسياسات RLS و RPC)
create function private.has_circle_perm(p_perm text, p_circle uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select private.has_circle_perm_for((select auth.uid()), p_perm, p_circle, (select auth.jwt() ->> 'aal')) $$;

create function private.has_student_perm(p_perm text, p_student uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select private.has_student_perm_for((select auth.uid()), p_perm, p_student, (select auth.jwt() ->> 'aal')) $$;

-- من يرى ملف شخص: نفسه، وطاقم مركزه، والطالب لمن يملك صلاحية عليه، وولي أمره لمن يملك صلاحية على ابنه،
-- والمعلم لمن يرى حلقته (طلابها وأولياء أمورهم يرون معلميهم)
create function private.can_see_profile(p uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (
    p = (select auth.uid())
    or private.has_permission('staff.read', null)
    or private.shares_center_with(p, 'staff.read')
    or exists (select 1 from public.students s where s.profile_id = p and private.has_student_perm('students.read', s.id))
    or exists (select 1 from public.guardian_students g where g.guardian_id = p and private.has_student_perm('students.read', g.student_id))
    or exists (select 1 from public.circle_teachers ct
               where ct.user_id = p and ct.valid_to is null and private.has_circle_perm('circles.read', ct.circle_id))
  )
$$;

create function private.can_see_center_via_student(p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.students s where s.home_center_id = p_center and private.has_student_perm('students.read', s.id))
$$;

-- ---------------------------------------------------------------- مراكز المستخدم (L1)
create or replace function private.user_center_ids(p_user uuid) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select m.center_id from public.center_memberships m where m.user_id = p_user and m.active
  union
  select s.home_center_id from public.students s where s.profile_id = p_user
  union
  select s.home_center_id from public.guardian_students g join public.students s on s.id = g.student_id where g.guardian_id = p_user
$$;

-- ---------------------------------------------------------------- السياسات
create policy circles_select on public.circles for select to authenticated
  using (private.has_circle_perm('circles.read', id));
create policy circle_teachers_select on public.circle_teachers for select to authenticated
  using (private.has_circle_perm('circles.read', circle_id));
create policy courses_select on public.courses for select to authenticated
  using (private.has_circle_perm('circles.read', circle_id));
create policy students_select on public.students for select to authenticated
  using (private.has_student_perm('students.read', id));
create policy guardian_students_select on public.guardian_students for select to authenticated
  using ((private.current_user_active() and guardian_id = (select auth.uid()))
         or private.has_student_perm('students.read', student_id));
create policy enrollments_select on public.enrollments for select to authenticated
  using (private.has_student_perm('students.read', student_id));

drop policy profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
  using (private.can_see_profile(id));

drop policy centers_select on public.centers;
create policy centers_select on public.centers for select to authenticated
  using (private.has_permission('centers.read', id) or private.can_see_center_via_student(id));

grant select on public.circles, public.circle_teachers, public.courses, public.students,
  public.guardian_students, public.enrollments to authenticated;

revoke all on function
  private.actor_ok(uuid), private.role_scope_allows(text, text, text), private.perm_is_sensitive(text),
  private.teaches_circle_for(uuid, uuid), private.has_circle_perm_for(uuid, text, uuid, text),
  private.has_student_perm_for(uuid, text, uuid, text), private.has_circle_perm(text, uuid),
  private.has_student_perm(text, uuid), private.can_see_profile(uuid), private.can_see_center_via_student(uuid)
  from public, anon, authenticated;
-- تُستدعى من سياسات RLS بصلاحيات المستخدم
grant execute on function
  private.has_circle_perm(text, uuid), private.has_student_perm(text, uuid),
  private.can_see_profile(uuid), private.can_see_center_via_student(uuid)
  to authenticated;
-- تُستدعى داخل دوال definer فقط، ومن مسار Admin (service_role) للفحص بفاعل محدد
grant execute on function
  private.has_circle_perm_for(uuid, text, uuid, text), private.has_student_perm_for(uuid, text, uuid, text)
  to service_role;
