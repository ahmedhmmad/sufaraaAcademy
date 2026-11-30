-- D225 ن-1 (spec/92): تسجيل طالب غير مسجل من تقرير المعلم الشهري باسم مستخدم مؤقت، وإكمال هويته لاحقاً.
-- (1) students.pending_identity: طالب أُنشئ من التقرير بلا رقم هوية («بيانات ناقصة»).
-- (2) اسم المستخدم المؤقت tmp.NNNN من تسلسل، و«tmp.» محجوزة: لا تُختار يدوياً عند الإنشاء ولا عند تغيير الاسم.
-- (3) users.create بعلامة pending_identity: طالب في مركز الحلقة بصلاحية students.create_from_sheet ورفع التقرير
--     للحلقة نفسها؛ ويُسجَّل في الحلقة من أول الشهر عند الإنشاء (حساب الدخول يُنشأ موقوفاً في الخادم).
-- (4) complete_student_identity: بعد حفظ الهوية المشفرة يصير اسم المستخدم = رقم الهوية (D170) وتزول العلامة.
-- التنفيذ بتغليف admin_op_check وapply_user_create دون نسخ جسميهما (كما في D166).

alter table public.students add column pending_identity boolean not null default false;

create sequence private.temp_student_seq;

-- ---------------------------------------------------------------- اسم المستخدم المؤقت
-- له الصلاحية في أي نطاق (أكاديمية أو مركز أو حلقة)؛ والتحقق الكامل بالحلقة في admin_op_check
create function private.user_circle_perm_any(p_actor uuid, p_perm text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.has_permission_for(p_actor, p_perm, null)
      or exists (select 1 from public.circles c where c.active and private.has_circle_perm_for(p_actor, p_perm, c.id))
$$;

create function private.next_temp_student_username() returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v text;
begin
  if not private.user_circle_perm_any((select auth.uid()), 'students.create_from_sheet') then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.create_from_sheet'));
  end if;
  loop
    v := 'tmp.' || lpad(nextval('private.temp_student_seq')::text, 4, '0');
    exit when not exists (select 1 from public.profiles p where p.username = v);
  end loop;
  return v;
end
$$;

-- ---------------------------------------------------------------- التفويض
alter function private.admin_op_check(uuid, text, text, uuid, jsonb) rename to admin_op_check_d166;

create function private.admin_op_check(
  p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb
) returns text
language plpgsql stable security definer
set search_path = ''
as $$
declare
  c public.circles;
  v_start date;
begin
  if p_op = 'users.create' and p_payload ? 'pending_identity' then
    if p_payload -> 'pending_identity' <> 'true'::jsonb then return 'validation:pending_identity'; end if;
    if p_payload ->> 'kind' is distinct from 'student' then return 'validation:kind'; end if;
    if p_payload ?| array['global_roles', 'membership_role', 'guardian_of', 'email', 'phone'] then
      return 'validation:pending_identity';
    end if;
    if coalesce(btrim(p_payload ->> 'full_name'), '') = '' then return 'validation:full_name'; end if;
    if coalesce(p_payload ->> 'username', '') !~ '^tmp[.][0-9]{4,8}$' then return 'validation:username'; end if;
    select * into c from public.circles where id = nullif(p_payload ->> 'circle_id', '')::uuid;
    if not found or not c.active or c.center_id is distinct from p_center then return 'validation:circle'; end if;
    begin
      v_start := (p_payload ->> 'start_date')::date;
    exception when others then
      return 'validation:start_date';
    end;
    if v_start is null or v_start > current_date or v_start < current_date - 400 then return 'validation:start_date'; end if;
    if not private.has_circle_perm_for(p_actor, 'students.create_from_sheet', c.id, p_aal) then
      return 'forbidden:students.create_from_sheet';
    end if;
    if not private.has_circle_perm_for(p_actor, 'reports.import_teacher_sheet', c.id, p_aal) then
      return 'forbidden:reports.import_teacher_sheet';
    end if;
    -- D118: لا يُنشأ طالب موجود في المركز (الاسم الكامل نفسه)
    if private.find_duplicate_student(p_center, p_payload ->> 'full_name', null) is not null then
      return 'validation:duplicate_student';
    end if;
    return null;
  end if;
  -- «tmp.» محجوزة لأسماء المستخدمين المؤقتة
  if p_op in ('users.create', 'users.change_username') and lower(coalesce(p_payload ->> 'username', '')) like 'tmp.%' then
    return 'validation:username_reserved';
  end if;
  if p_op = 'users.create' and p_payload ? 'start_date' then return 'validation:start_date'; end if;
  -- حساب الطالب المؤقت لا يُفعَّل ولا تُعاد كلمته ولا يُغيَّر اسمه إلا بإكمال هويته (ن-3)
  if p_op in ('users.enable', 'users.reset_password', 'users.change_username')
     and exists (select 1 from public.students s where s.profile_id = nullif(p_payload ->> 'user_id', '')::uuid and s.pending_identity) then
    return 'validation:identity_pending';
  end if;
  return private.admin_op_check_d166(p_actor, p_aal, p_op, p_center, p_payload);
end
$$;

-- ---------------------------------------------------------------- التنفيذ
alter function private.apply_user_create(uuid, uuid) rename to apply_user_create_base;

create function private.apply_user_create(p_intent uuid, p_user_id uuid) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  p jsonb;
  v_out jsonb;
  v_student uuid;
  c public.circles;
begin
  select payload into p from private.admin_intents where id = p_intent;
  v_out := private.apply_user_create_base(p_intent, p_user_id);
  if p -> 'pending_identity' = 'true'::jsonb then
    v_student := (v_out ->> 'student_id')::uuid;
    select * into c from public.circles where id = (p ->> 'circle_id')::uuid;
    update public.students set pending_identity = true where id = v_student;
    begin
      insert into public.enrollments (student_id, circle_id, center_id, start_date, program)
      values (v_student, c.id, c.center_id, (p ->> 'start_date')::date, nullif(p ->> 'program', ''));
    exception when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
    end;
  end if;
  return v_out;
end
$$;

-- ---------------------------------------------------------------- إكمال الهوية
-- يُستدعى من الخادم بعد حفظ الهوية المشفرة (store_national_id) وتغيير بريد الدخول في Auth.
create function private.complete_student_identity(p_actor uuid, p_person uuid, p_username text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_student uuid;
  v_old text;
begin
  select s.id into v_student from public.students s where s.profile_id = p_person and s.pending_identity;
  if v_student is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'identity_not_pending')); end if;
  if not private.national_id_can_write(p_actor, p_person) then perform private.raise_error('forbidden'); end if;
  if not exists (select 1 from public.profiles p where p.id = p_person and p.national_id_hash is not null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'national_id_missing'));
  end if;
  if p_username is null or p_username !~ '^[a-z0-9._]{4,30}$' or p_username like 'tmp.%' or p_username like 'tel.%' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  select username into v_old from public.profiles where id = p_person;
  perform private.act_as(p_actor);
  begin
    update public.profiles set username = p_username, must_change_password = true where id = p_person;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'username_taken'));
  end;
  update public.students set pending_identity = false where id = v_student;
  perform audit.log('student_identity_completed', 'profiles', p_person::text, null,
                    array['username', 'must_change_password'], jsonb_build_object('old_username', v_old));
  return jsonb_build_object('user_id', p_person, 'student_id', v_student, 'username', p_username);
end
$$;

-- ---------------------------------------------------------------- المنح
revoke all on function private.next_temp_student_username(), private.user_circle_perm_any(uuid, text),
  private.admin_op_check(uuid, text, text, uuid, jsonb), private.admin_op_check_d166(uuid, text, text, uuid, jsonb),
  private.apply_user_create(uuid, uuid), private.apply_user_create_base(uuid, uuid),
  private.complete_student_identity(uuid, uuid, text) from public, anon, authenticated;
grant execute on function private.next_temp_student_username(), private.user_circle_perm_any(uuid, text) to authenticated;
-- admin_op_check تستدعيها authorize_admin_action (definer) فلا منح لها، كما كانت
grant execute on function private.apply_user_create(uuid, uuid), private.apply_user_create_base(uuid, uuid),
  private.complete_student_identity(uuid, uuid, text) to service_role;

create function public.next_temp_student_username() returns text
language sql security invoker set search_path = '' as $$ select private.next_temp_student_username() $$;
create function public.admin_complete_student_identity(p_actor uuid, p_person uuid, p_username text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.complete_student_identity(p_actor, p_person, p_username) $$;
revoke all on function public.next_temp_student_username(), public.admin_complete_student_identity(uuid, uuid, text) from public, anon;
revoke all on function public.admin_complete_student_identity(uuid, uuid, text) from authenticated;
grant execute on function public.next_temp_student_username() to authenticated;
grant execute on function public.admin_complete_student_identity(uuid, uuid, text) to service_role;
