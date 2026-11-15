-- D103: النقل. (1) طالب بين حلقات/دورات مركزه (من يملك enrollments.manage)، أو إلى مركز آخر (الإدارة فقط:
-- enrollments.cross_center، D3). (2) عضو طاقم من مركز إلى آخر (staff.transfer، للإدارة). كل نقل عملية ذرّية واحدة.

create function private.transfer_student(
  p_student uuid, p_from_enrollment uuid, p_to_circle uuid, p_to_center uuid, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  e public.enrollments;
  oc public.circles;
  c public.circles;
  v_center uuid;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  if s.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_is_not_active')); end if;
  v_center := coalesce(p_to_center, s.home_center_id);

  if v_center <> s.home_center_id then
    -- بين المراكز: الإدارة فقط (D3)، وتُنهى كل تسجيلاته القائمة (حلقات المركز القديم)
    perform private.require_perm('students.manage', s.home_center_id);
    perform private.require_perm('enrollments.cross_center', v_center);
    perform private.check_version(p_expected_version, s.version);
    if not exists (select 1 from public.centers where id = v_center and active) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
    end if;
    update public.enrollments set status = 'transferred', end_date = greatest(start_date, current_date)
    where student_id = s.id and status = 'active';
    update public.students set home_center_id = v_center where id = s.id;
  else
    if p_to_circle is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('to_circle'))); end if;
    if p_from_enrollment is not null then
      select * into e from public.enrollments where id = p_from_enrollment and student_id = s.id for update;
      if not found then perform private.raise_error('not_found'); end if;
      if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
      if e.circle_id = p_to_circle then perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled')); end if;
      select * into oc from public.circles where id = e.circle_id;
      perform private.require_perm('enrollments.manage', oc.center_id, oc.type);
      update public.enrollments set status = 'transferred', end_date = greatest(start_date, current_date) where id = e.id;
    end if;
  end if;

  if p_to_circle is not null then
    select * into c from public.circles where id = p_to_circle;
    if not found then perform private.raise_error('not_found'); end if;
    if c.center_id <> v_center then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_in_center')); end if;
    perform private.enroll_student(s.id, p_to_circle, current_date, null);
  end if;
  return jsonb_build_object('student_id', s.id, 'center_id', v_center, 'circle_id', p_to_circle);
end
$$;

create function private.transfer_staff(p_user uuid, p_from_center uuid, p_to_center uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_roles text[];
  r text;
begin
  if p_from_center = p_to_center then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('to_center'))); end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then perform private.raise_error('not_found'); end if;
  perform private.require_perm('staff.transfer', p_from_center);
  perform private.require_perm('staff.transfer', p_to_center);
  if not exists (select 1 from public.centers where id = p_to_center and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
  end if;
  if exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_from_center and role = 'center_supervisor' and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'supervisor_must_be_replaced_first'));
  end if;
  select array_agg(distinct role) into v_roles from public.center_memberships
  where user_id = p_user and center_id = p_from_center and active and role in ('teacher', 'staff');
  if v_roles is null then perform private.raise_error('not_found'); end if;

  -- ينتهي إسناده لحلقات المركز القديم
  update public.circle_teachers t set valid_to = greatest(t.valid_from, current_date)
  from public.circles c
  where t.circle_id = c.id and c.center_id = p_from_center and t.user_id = p_user and t.valid_to is null;
  update public.center_memberships set active = false, valid_to = greatest(valid_from, current_date)
  where user_id = p_user and center_id = p_from_center and active and role = any (v_roles);
  foreach r in array v_roles loop
    if not exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_to_center and role = r and active) then
      insert into public.center_memberships (user_id, center_id, role, valid_from) values (p_user, p_to_center, r, current_date);
    end if;
  end loop;
  return jsonb_build_object('user_id', p_user, 'from_center', p_from_center, 'to_center', p_to_center, 'roles', to_jsonb(v_roles));
end
$$;

create function public.transfer_student(p_student uuid, p_from_enrollment uuid default null, p_to_circle uuid default null, p_to_center uuid default null, p_expected_version int default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.transfer_student(p_student, p_from_enrollment, p_to_circle, p_to_center, p_expected_version) $$;
create function public.transfer_staff(p_user uuid, p_from_center uuid, p_to_center uuid)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.transfer_staff(p_user, p_from_center, p_to_center) $$;

revoke all on function private.transfer_student(uuid, uuid, uuid, uuid, int), private.transfer_staff(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function public.transfer_student(uuid, uuid, uuid, uuid, int), public.transfer_staff(uuid, uuid, uuid) from public, anon;
grant execute on function public.transfer_student(uuid, uuid, uuid, uuid, int), public.transfer_staff(uuid, uuid, uuid) to authenticated;
grant execute on function private.transfer_student(uuid, uuid, uuid, uuid, int), private.transfer_staff(uuid, uuid, uuid) to authenticated;
