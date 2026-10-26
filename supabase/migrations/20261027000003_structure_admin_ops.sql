-- 12: تحديث عمليات Admin API للهيكل الإداري:
--   * إنشاء طالب ينشئ صف students تلقائياً، وإنشاء ولي أمر يربطه بأبنائه (guardian_of)
--   * إعادة تعيين كلمة مرور طالب تعمل بنطاق المعلم (O) وولي الأمر (K) (يعالج L1)

create or replace function private.admin_op_check(
  p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb
) returns text
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_kind text;
  v_perm text;
  v_role text;
  v_target uuid;
  v_tkind text;
  v_has_global boolean;
  v_student uuid;
begin
  if p_op = 'users.create' then
    v_kind := p_payload ->> 'kind';
    if v_kind not in ('staff', 'student', 'guardian') then return 'validation:kind'; end if;
    if coalesce(btrim(p_payload ->> 'full_name'), '') = '' then return 'validation:full_name'; end if;
    v_perm := case v_kind
      when 'staff' then 'users.create_staff'
      when 'student' then 'users.create_student'
      else 'users.create_guardian' end;
    if p_payload ? 'global_roles' and jsonb_typeof(p_payload -> 'global_roles') <> 'array' then
      return 'validation:global_roles';
    end if;
    v_has_global := jsonb_array_length(coalesce(p_payload -> 'global_roles', '[]'::jsonb)) > 0;
    v_role := p_payload ->> 'membership_role';

    if v_has_global then
      if v_kind <> 'staff' then return 'validation:global_roles_only_for_staff'; end if;
      if exists (
        select 1 from jsonb_array_elements_text(p_payload -> 'global_roles') g
        where g not in ('admin', 'general_supervisor', 'secretary', 'hifz_supervisor',
                        'courses_supervisor', 'accountant')
      ) then return 'validation:global_role'; end if;
      if not private.has_permission_for(p_actor, 'roles.assign_global', null, p_aal) then
        return 'forbidden:roles.assign_global';
      end if;
    end if;

    if v_role is not null then
      if v_kind <> 'staff' or p_center is null then return 'validation:membership'; end if;
      if v_role not in ('center_supervisor', 'teacher', 'staff') then return 'validation:membership_role'; end if;
      if v_role = 'center_supervisor'
         and not private.has_permission_for(p_actor, 'centers.assign_supervisor', p_center, p_aal) then
        return 'forbidden:centers.assign_supervisor';
      end if;
    end if;

    if v_kind = 'staff' and v_role is null and not v_has_global then return 'validation:staff_needs_role'; end if;
    if p_center is null and not v_has_global then return 'validation:center_required'; end if;
    if p_center is not null and not exists (select 1 from public.centers c where c.id = p_center and c.active) then
      return 'validation:center';
    end if;

    if v_kind = 'student' and coalesce(p_payload ->> 'username', '') = '' then return 'validation:username'; end if;
    if v_kind = 'guardian' and coalesce(p_payload ->> 'phone', '') = '' then return 'validation:phone'; end if;
    if v_kind = 'staff' and coalesce(p_payload ->> 'email', p_payload ->> 'username', '') = '' then
      return 'validation:identifier';
    end if;

    -- ربط ولي الأمر بأبنائه عند الإنشاء: صلاحية guardians.link على مركز كل طالب
    if p_payload ? 'guardian_of' then
      if v_kind <> 'guardian' then return 'validation:guardian_of_only_for_guardian'; end if;
      if jsonb_typeof(p_payload -> 'guardian_of') <> 'array'
         or jsonb_array_length(p_payload -> 'guardian_of') > 10 then
        return 'validation:guardian_of';
      end if;
      if exists (
        select 1 from jsonb_array_elements_text(p_payload -> 'guardian_of') x
        where not exists (select 1 from public.students s where s.id::text = x)
      ) then return 'validation:guardian_of_student'; end if;
      if exists (
        select 1 from jsonb_array_elements_text(p_payload -> 'guardian_of') x
        join public.students s on s.id::text = x
        where not private.has_permission_for(p_actor, 'guardians.link', s.home_center_id, p_aal)
      ) then return 'forbidden:guardians.link'; end if;
    end if;

    if not private.has_permission_for(p_actor, v_perm, p_center, p_aal) then
      return 'forbidden:' || v_perm;
    end if;
    return null;
  end if;

  -- عمليات على حساب أو جهاز قائم
  if p_op = 'devices.revoke' then
    select d.user_id into v_target from public.devices d
    where d.id = nullif(p_payload ->> 'device_id', '')::uuid;
  else
    v_target := nullif(p_payload ->> 'user_id', '')::uuid;
  end if;
  if v_target is null then return 'not_found'; end if;

  select pr.account_kind into v_tkind from public.profiles pr where pr.id = v_target;
  if v_tkind is null then return 'not_found'; end if;

  if v_target = p_actor and p_op in ('users.disable', 'users.reset_password', 'users.reset_mfa') then
    return 'forbidden:self';
  end if;

  -- كلمة مرور طالب: مركزه، أو معلم إحدى حلقاته (O)، أو ولي أمره (K). لا قيد رتبة: الطالب بلا دور إداري.
  if p_op = 'users.reset_password' and v_tkind = 'student' then
    select s.id into v_student from public.students s where s.profile_id = v_target;
    if v_student is not null
       and private.has_student_perm_for(p_actor, 'students.reset_password', v_student, p_aal) then
      return null;
    end if;
    if v_student is null
       and private.has_permission_for(p_actor, 'students.reset_password', null, p_aal) then
      return null;  -- حساب طالب بلا صف students بعد: صلاحية الأكاديمية فقط
    end if;
    return 'forbidden:students.reset_password';
  end if;

  if private.user_rank(p_actor) < 5 and private.user_rank(p_actor) <= private.user_rank(v_target) then
    return 'forbidden:rank';
  end if;

  v_perm := case p_op
    when 'users.disable' then 'users.disable'
    when 'users.reset_mfa' then 'users.reset_mfa'
    when 'devices.revoke' then 'devices.revoke'
    when 'users.reset_password' then case v_tkind
      when 'staff' then 'staff.reset_password'
      else 'guardians.reset_password' end
    when 'users.change_username' then case v_tkind
      when 'staff' then 'staff.manage'
      when 'student' then 'students.manage'
      else null end
  end;
  if v_perm is null then return 'validation:no_username_for_kind'; end if;

  -- إعادة تعيين MFA لمدير تتطلب رقابة مزدوجة (SoD-9)، وهي غير مفعّلة بعد
  if p_op = 'users.reset_mfa'
     and exists (select 1 from public.user_global_roles ur where ur.user_id = v_target and ur.role = 'admin') then
    return 'forbidden:dual_control_unavailable';
  end if;

  if private.has_permission_for(p_actor, v_perm, null, p_aal)
     or exists (
       select 1 from private.user_center_ids(v_target) c
       where private.has_permission_for(p_actor, v_perm, c, p_aal)
     ) then
    return null;
  end if;
  return 'forbidden:' || v_perm;
end
$$;

create or replace function private.apply_user_create(p_intent uuid, p_user_id uuid) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v private.admin_intents;
  p jsonb;
  r text;
  v_student uuid;
  v_first boolean := true;
begin
  select * into v from private.admin_intents where id = p_intent for update;
  if not found or v.status <> 'executing' or v.operation <> 'users.create' then
    perform private.raise_error('invalid_state');
  end if;
  p := v.payload;
  perform private.act_as(v.actor_id);

  insert into public.profiles (id, full_name, account_kind, username, phone, email, gender, birth_date,
                               must_change_password)
  values (p_user_id, btrim(p ->> 'full_name'), p ->> 'kind',
          nullif(p ->> 'username', ''), nullif(p ->> 'phone', ''), nullif(p ->> 'email', ''),
          nullif(p ->> 'gender', ''), nullif(p ->> 'birth_date', '')::date, true);

  for r in select jsonb_array_elements_text(coalesce(p -> 'global_roles', '[]'::jsonb)) loop
    insert into public.user_global_roles (user_id, role, granted_by) values (p_user_id, r, v.actor_id);
  end loop;

  if p ->> 'membership_role' is not null then
    insert into public.center_memberships (user_id, center_id, role)
    values (p_user_id, v.center_id, p ->> 'membership_role');
  end if;

  -- الطالب: صف students في مركز الإنشاء
  if p ->> 'kind' = 'student' then
    insert into public.students (profile_id, home_center_id) values (p_user_id, v.center_id) returning id into v_student;
  end if;

  -- ولي الأمر: ربط بالأبناء (الأول أساسي إن لم يكن لابنه ولي أساسي)
  for r in select jsonb_array_elements_text(coalesce(p -> 'guardian_of', '[]'::jsonb)) loop
    insert into public.guardian_students (guardian_id, student_id, relation, is_primary)
    values (p_user_id, r::uuid, 'other',
            v_first and not exists (select 1 from public.guardian_students g where g.student_id = r::uuid and g.is_primary));
    v_first := false;
  end loop;

  update private.admin_intents
     set status = 'succeeded', external_ref = p_user_id::text, completed_at = now(),
         result = jsonb_build_object('user_id', p_user_id, 'student_id', v_student)
   where id = p_intent;
  return jsonb_build_object('user_id', p_user_id, 'student_id', v_student);
end
$$;
