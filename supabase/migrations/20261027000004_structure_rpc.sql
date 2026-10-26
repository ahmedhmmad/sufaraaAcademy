-- 13: دوال RPC للهيكل الإداري (spec/05 §2). منطق العمل والصلاحيات داخل القاعدة؛ الواجهات تستدعيها فقط.
-- النمط: دالة SECURITY DEFINER في private + غلاف SECURITY INVOKER في public (يستدعيه PostgREST).
-- لا كتابة مباشرة على الجداول من authenticated. الخطأ بصيغة private.raise_error (spec/01 §5).

create function private.require_perm(p_perm text, p_center uuid, p_circle_type text default null) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission(p_perm, p_center, p_circle_type) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', p_perm));
  end if;
end
$$;

create function private.check_version(p_expected int, p_actual int) returns void
language plpgsql immutable set search_path = ''
as $$
begin
  if p_expected is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('expected_version')));
  end if;
  if p_expected <> p_actual then
    perform private.raise_error('stale_version', jsonb_build_object('current_version', p_actual));
  end if;
end
$$;

-- ---------------------------------------------------------------- المراكز
-- مفاتيح الإعدادات المسموحة وقيمها (أي مفتاح آخر مرفوض)
create function private.validate_center_settings(p_settings jsonb) returns void
language plpgsql immutable set search_path = ''
as $$
declare k text;
begin
  if jsonb_typeof(p_settings) <> 'object' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings')));
  end if;
  for k in select jsonb_object_keys(p_settings) loop
    if k in ('allow_supervisor_manage', 'quantity_mismatch_alert') then
      if jsonb_typeof(p_settings -> k) <> 'boolean' then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    elsif k in ('recitation_edit_days', 'sync_backdate_days') then
      if jsonb_typeof(p_settings -> k) <> 'number' or (p_settings ->> k)::numeric not between 0 and 90 then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    elsif k = 'max_quarters' then
      if jsonb_typeof(p_settings -> k) <> 'number' or (p_settings ->> k)::numeric not between 4 and 400 then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    else
      perform private.raise_error('validation_failed', jsonb_build_object('unknown_setting', k));
    end if;
  end loop;
end
$$;

create function private.upsert_center(
  p_id uuid, p_name text, p_code text, p_country text, p_currency text, p_timezone text,
  p_address text, p_phone text, p_active boolean, p_settings jsonb, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.centers;
  v_settings jsonb;
begin
  if p_timezone is not null and not exists (select 1 from pg_timezone_names where name = p_timezone) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('timezone')));
  end if;
  if p_settings is not null then
    perform private.validate_center_settings(p_settings);
  end if;

  if p_id is null then
    perform private.require_perm('centers.manage', null);
    if p_settings is not null then
      perform private.require_perm('center_settings.manage', null);
    end if;
    begin
      insert into public.centers (name, code, country_code, currency, timezone, address, phone, active, settings)
      values (btrim(p_name), upper(btrim(p_code)), upper(p_country), upper(p_currency),
              coalesce(p_timezone, 'UTC'), nullif(btrim(p_address), ''), nullif(btrim(p_phone), ''),
              coalesce(p_active, true), coalesce(p_settings, '{}'::jsonb))
      returning * into c;
    exception
      when unique_violation then
        perform private.raise_error('conflict', jsonb_build_object('field', 'name_or_code'));
      when check_violation or not_null_violation then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'code', 'country', 'currency')));
    end;
    return to_jsonb(c);
  end if;

  select * into c from public.centers where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('centers.manage', p_id);
  perform private.check_version(p_expected_version, c.version);
  if p_settings is not null then
    perform private.require_perm('center_settings.manage', p_id);
    v_settings := c.settings || p_settings;
  end if;
  -- بلد المركز وعملته لا يتغيران إن وُجدت حركات مالية (يُفحص عند بناء المالية؛ هنا نمنع التغيير الصامت)
  if (p_country is not null and upper(p_country) <> c.country_code) or (p_currency is not null and upper(p_currency) <> c.currency) then
    if exists (select 1 from public.students s where s.home_center_id = c.id) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'country_currency_locked_after_first_student'));
    end if;
  end if;
  begin
    update public.centers set
      name = coalesce(btrim(p_name), name),
      code = coalesce(upper(btrim(p_code)), code),
      country_code = coalesce(upper(p_country), country_code),
      currency = coalesce(upper(p_currency), currency),
      timezone = coalesce(p_timezone, timezone),
      address = case when p_address is null then address else nullif(btrim(p_address), '') end,
      phone = case when p_phone is null then phone else nullif(btrim(p_phone), '') end,
      active = coalesce(p_active, active),
      settings = coalesce(v_settings, settings)
    where id = p_id returning * into c;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('field', 'name_or_code'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'code', 'country', 'currency')));
  end;
  return to_jsonb(c);
end
$$;

-- ---------------------------------------------------------------- العضويات
create function private.set_center_membership(
  p_user uuid, p_center uuid, p_role text, p_active boolean, p_valid_from date, p_valid_to date
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  m public.center_memberships;
begin
  if p_role not in ('center_supervisor', 'teacher', 'staff') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('role')));
  end if;
  if not exists (select 1 from public.centers where id = p_center) then perform private.raise_error('not_found'); end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then
    perform private.raise_error('not_found');
  end if;
  if p_role = 'center_supervisor' then
    perform private.require_perm('centers.assign_supervisor', p_center);
  else
    perform private.require_perm('staff.manage', p_center);
  end if;

  select * into m from public.center_memberships
  where user_id = p_user and center_id = p_center and role = p_role and active for update;
  if found then
    update public.center_memberships set
      active = coalesce(p_active, true),
      valid_from = coalesce(p_valid_from, valid_from),
      valid_to = case when p_valid_to is null then valid_to else p_valid_to end
    where id = m.id returning * into m;
  else
    if p_active is false then
      perform private.raise_error('not_found');
    end if;
    begin
      insert into public.center_memberships (user_id, center_id, role, valid_from, valid_to)
      values (p_user, p_center, p_role, coalesce(p_valid_from, current_date), p_valid_to)
      returning * into m;
    exception when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('valid_from', 'valid_to')));
    end;
  end if;
  return to_jsonb(m);
end
$$;

-- ---------------------------------------------------------------- الحلقات
create function private.upsert_circle(
  p_id uuid, p_center uuid, p_name text, p_type text, p_gender text, p_level text,
  p_schedule jsonb, p_capacity int, p_active boolean, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  if p_id is null then
    if p_type not in ('hifz', 'course') or p_center is null then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('center', 'type')));
    end if;
    if not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
    perform private.require_perm('circles.manage', p_center, p_type);
    begin
      insert into public.circles (center_id, name, type, gender, level, schedule, capacity, active)
      values (p_center, btrim(p_name), p_type, coalesce(p_gender, 'mixed'), nullif(btrim(p_level), ''),
              coalesce(p_schedule, '{}'::jsonb), p_capacity, coalesce(p_active, true))
      returning * into c;
    exception
      when unique_violation then
        perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
      when check_violation or not_null_violation then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'gender', 'capacity')));
    end;
    return to_jsonb(c);
  end if;

  select * into c from public.circles where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  perform private.check_version(p_expected_version, c.version);
  if (p_center is not null and p_center <> c.center_id) or (p_type is not null and p_type <> c.type) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_center_and_type_are_immutable'));
  end if;
  -- إيقاف الحلقة يتطلب إنهاء تسجيلاتها أولاً (لا يضيع طالب بصمت)
  if p_active is false and c.active and exists (select 1 from public.enrollments e where e.circle_id = c.id and e.status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_active_enrollments'));
  end if;
  -- خفض السعة تحت عدد المسجلين مرفوض
  if p_capacity is not null and p_capacity < (select count(*) from public.enrollments e where e.circle_id = c.id and e.status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'capacity_below_active_enrollments'));
  end if;
  begin
    update public.circles set
      name = coalesce(btrim(p_name), name),
      gender = coalesce(p_gender, gender),
      level = case when p_level is null then level else nullif(btrim(p_level), '') end,
      schedule = coalesce(p_schedule, schedule),
      capacity = coalesce(p_capacity, capacity),
      active = coalesce(p_active, active),
      archived_at = case when p_active is false and active then now() when p_active is true then null else archived_at end
    where id = p_id returning * into c;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'gender', 'capacity')));
  end;
  return to_jsonb(c);
end
$$;

create function private.assign_circle_teacher(
  p_circle uuid, p_user uuid, p_kind text, p_valid_from date, p_valid_to date
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  t public.circle_teachers;
  v_from date := coalesce(p_valid_from, current_date);
begin
  if p_kind not in ('main', 'assistant') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if not c.active then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_not_active')); end if;

  -- تعيين رئيسي جديد ينهي الرئيسي الحالي (إن كان غير هذا المعلم) في نفس العملية
  if p_kind = 'main' then
    update public.circle_teachers set valid_to = greatest(valid_from, v_from - 1)
    where circle_id = p_circle and kind = 'main' and valid_to is null and user_id <> p_user;
  end if;

  select * into t from public.circle_teachers where circle_id = p_circle and user_id = p_user and valid_to is null for update;
  if found then
    update public.circle_teachers set kind = p_kind, valid_to = p_valid_to where id = t.id returning * into t;
  else
    begin
      insert into public.circle_teachers (circle_id, user_id, kind, valid_from, valid_to)
      values (p_circle, p_user, p_kind, v_from, p_valid_to) returning * into t;
    exception when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('valid_from', 'valid_to')));
    end;
  end if;
  return to_jsonb(t);
end
$$;

create function private.end_circle_teacher(p_circle uuid, p_user uuid, p_valid_to date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  t public.circle_teachers;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  update public.circle_teachers set valid_to = greatest(valid_from, coalesce(p_valid_to, current_date))
  where circle_id = p_circle and user_id = p_user and valid_to is null returning * into t;
  if not found then perform private.raise_error('not_found'); end if;
  return to_jsonb(t);
end
$$;

-- ---------------------------------------------------------------- الدورات
create function private.upsert_course(
  p_circle uuid, p_title text, p_subject text, p_start_date date, p_end_date date,
  p_syllabus text, p_pass_mark numeric, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  k public.courses;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('courses.manage', c.center_id);
  select * into k from public.courses where circle_id = p_circle for update;
  begin
    if not found then
      insert into public.courses (circle_id, title, subject, start_date, end_date, syllabus, pass_mark)
      values (p_circle, btrim(p_title), nullif(btrim(p_subject), ''), p_start_date, p_end_date, p_syllabus, coalesce(p_pass_mark, 60))
      returning * into k;
    else
      perform private.check_version(p_expected_version, k.version);
      update public.courses set
        title = coalesce(btrim(p_title), title),
        subject = case when p_subject is null then subject else nullif(btrim(p_subject), '') end,
        start_date = coalesce(p_start_date, start_date),
        end_date = coalesce(p_end_date, end_date),
        syllabus = coalesce(p_syllabus, syllabus),
        pass_mark = coalesce(p_pass_mark, pass_mark)
      where id = k.id returning * into k;
    end if;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'start_date', 'end_date', 'pass_mark')));
  end;
  return to_jsonb(k);
end
$$;

-- ---------------------------------------------------------------- الطلاب
create function private.update_student(
  p_student uuid, p_home_center uuid, p_joined_at date, p_status text, p_initial_level text, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_status text;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('students.manage', s.home_center_id);
  perform private.check_version(p_expected_version, s.version);
  v_status := coalesce(p_status, s.status);
  if v_status not in ('active', 'suspended', 'left', 'graduated') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('status')));
  end if;

  -- نقل إلى مركز آخر: صلاحية على المركزين، وتُنهى تسجيلاته النشطة (حلقات المركز القديم)
  if p_home_center is not null and p_home_center <> s.home_center_id then
    perform private.require_perm('students.manage', p_home_center);
    if not exists (select 1 from public.centers where id = p_home_center and active) then perform private.raise_error('not_found'); end if;
    update public.enrollments set status = 'transferred', end_date = current_date
    where student_id = s.id and status = 'active';
  end if;
  -- مغادرة أو تخرج أو إيقاف: تنتهي التسجيلات النشطة
  if v_status in ('left', 'graduated', 'suspended') and s.status = 'active' then
    update public.enrollments set status = 'ended', end_date = current_date
    where student_id = s.id and status = 'active';
  end if;

  update public.students set
    home_center_id = coalesce(p_home_center, home_center_id),
    joined_at = coalesce(p_joined_at, joined_at),
    status = v_status,
    left_at = case when v_status = 'left' then coalesce(left_at, current_date) else null end,
    initial_level = case when p_initial_level is null then initial_level else nullif(btrim(p_initial_level), '') end
  where id = s.id returning * into s;
  return to_jsonb(s);
end
$$;

-- ---------------------------------------------------------------- التسجيل
create function private.enroll_student(p_student uuid, p_circle uuid, p_start_date date, p_client_op_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  e public.enrollments;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  perform private.require_perm('enrollments.manage', c.center_id, c.type);

  -- إعادة الإرسال بنفس المعرّف ترجع السجل الأصلي دون تكرار (موبايل بلا اتصال)
  if p_client_op_id is not null then
    select * into e from public.enrollments where created_by = (select auth.uid()) and client_op_id = p_client_op_id;
    if found then return to_jsonb(e); end if;
  end if;
  begin
    insert into public.enrollments (student_id, circle_id, center_id, start_date, client_op_id)
    values (p_student, p_circle, c.center_id, coalesce(p_start_date, current_date), p_client_op_id)
    returning * into e;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date')));
  end;
  return to_jsonb(e);
end
$$;

create function private.end_enrollment(p_enrollment uuid, p_end_date date, p_status text, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.enrollments;
  c public.circles;
begin
  if p_status not in ('ended', 'transferred') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('status')));
  end if;
  select * into e from public.enrollments where id = p_enrollment for update;
  if not found then perform private.raise_error('not_found'); end if;
  select * into c from public.circles where id = e.circle_id;
  perform private.require_perm('enrollments.manage', c.center_id, c.type);
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
  begin
    update public.enrollments set status = p_status, end_date = coalesce(p_end_date, current_date)
    where id = e.id returning * into e;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('end_date')));
  end;
  return to_jsonb(e);
end
$$;

-- ---------------------------------------------------------------- أولياء الأمور
create function private.link_guardian(p_guardian uuid, p_student uuid, p_relation text, p_is_primary boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  g public.guardian_students;
begin
  if p_relation not in ('father', 'mother', 'other') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('relation')));
  end if;
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('guardians.link', s.home_center_id);
  if not exists (select 1 from public.profiles where id = p_guardian and active) then perform private.raise_error('not_found'); end if;
  if p_guardian = s.profile_id then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_cannot_be_own_guardian'));
  end if;

  if p_is_primary then
    update public.guardian_students set is_primary = false where student_id = p_student and guardian_id <> p_guardian and is_primary;
  end if;
  insert into public.guardian_students (guardian_id, student_id, relation, is_primary)
  values (p_guardian, p_student, p_relation, coalesce(p_is_primary, false))
  on conflict (guardian_id, student_id) do update
    set relation = excluded.relation, is_primary = excluded.is_primary
  returning * into g;
  return to_jsonb(g);
end
$$;

create function private.unlink_guardian(p_guardian uuid, p_student uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare s public.students;
begin
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('guardians.link', s.home_center_id);
  delete from public.guardian_students where guardian_id = p_guardian and student_id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
end
$$;

-- ---------------------------------------------------------------- الأغلفة العامة (SECURITY INVOKER)
create function public.upsert_center(
  p_id uuid default null, p_name text default null, p_code text default null, p_country text default null,
  p_currency text default null, p_timezone text default null, p_address text default null, p_phone text default null,
  p_active boolean default null, p_settings jsonb default null, p_expected_version int default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.upsert_center(p_id, p_name, p_code, p_country, p_currency, p_timezone, p_address, p_phone, p_active, p_settings, p_expected_version) $$;

create function public.set_center_membership(
  p_user uuid, p_center uuid, p_role text, p_active boolean default true, p_valid_from date default null, p_valid_to date default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_center_membership(p_user, p_center, p_role, p_active, p_valid_from, p_valid_to) $$;

create function public.upsert_circle(
  p_id uuid default null, p_center uuid default null, p_name text default null, p_type text default null,
  p_gender text default null, p_level text default null, p_schedule jsonb default null, p_capacity int default null,
  p_active boolean default null, p_expected_version int default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.upsert_circle(p_id, p_center, p_name, p_type, p_gender, p_level, p_schedule, p_capacity, p_active, p_expected_version) $$;

create function public.assign_circle_teacher(
  p_circle uuid, p_user uuid, p_kind text default 'main', p_valid_from date default null, p_valid_to date default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.assign_circle_teacher(p_circle, p_user, p_kind, p_valid_from, p_valid_to) $$;

create function public.end_circle_teacher(p_circle uuid, p_user uuid, p_valid_to date default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.end_circle_teacher(p_circle, p_user, p_valid_to) $$;

create function public.upsert_course(
  p_circle uuid, p_title text default null, p_subject text default null, p_start_date date default null,
  p_end_date date default null, p_syllabus text default null, p_pass_mark numeric default null, p_expected_version int default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.upsert_course(p_circle, p_title, p_subject, p_start_date, p_end_date, p_syllabus, p_pass_mark, p_expected_version) $$;

create function public.update_student(
  p_student uuid, p_home_center uuid default null, p_joined_at date default null, p_status text default null,
  p_initial_level text default null, p_expected_version int default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.update_student(p_student, p_home_center, p_joined_at, p_status, p_initial_level, p_expected_version) $$;

create function public.enroll_student(p_student uuid, p_circle uuid, p_start_date date default null, p_client_op_id uuid default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.enroll_student(p_student, p_circle, p_start_date, p_client_op_id) $$;

create function public.end_enrollment(p_enrollment uuid, p_end_date date default null, p_status text default 'ended', p_expected_version int default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.end_enrollment(p_enrollment, p_end_date, p_status, p_expected_version) $$;

create function public.link_guardian(p_guardian uuid, p_student uuid, p_relation text default 'other', p_is_primary boolean default false)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.link_guardian(p_guardian, p_student, p_relation, p_is_primary) $$;

create function public.unlink_guardian(p_guardian uuid, p_student uuid)
returns void language sql security invoker set search_path = ''
as $$ select private.unlink_guardian(p_guardian, p_student) $$;

-- ---------------------------------------------------------------- الامتيازات
revoke all on function
  private.require_perm(text, uuid, text), private.check_version(int, int), private.validate_center_settings(jsonb),
  private.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int),
  private.set_center_membership(uuid, uuid, text, boolean, date, date),
  private.upsert_circle(uuid, uuid, text, text, text, text, jsonb, int, boolean, int),
  private.assign_circle_teacher(uuid, uuid, text, date, date), private.end_circle_teacher(uuid, uuid, date),
  private.upsert_course(uuid, text, text, date, date, text, numeric, int),
  private.update_student(uuid, uuid, date, text, text, int),
  private.enroll_student(uuid, uuid, date, uuid), private.end_enrollment(uuid, date, text, int),
  private.link_guardian(uuid, uuid, text, boolean), private.unlink_guardian(uuid, uuid)
  from public, anon, authenticated;
grant execute on function
  private.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int),
  private.set_center_membership(uuid, uuid, text, boolean, date, date),
  private.upsert_circle(uuid, uuid, text, text, text, text, jsonb, int, boolean, int),
  private.assign_circle_teacher(uuid, uuid, text, date, date), private.end_circle_teacher(uuid, uuid, date),
  private.upsert_course(uuid, text, text, date, date, text, numeric, int),
  private.update_student(uuid, uuid, date, text, text, int),
  private.enroll_student(uuid, uuid, date, uuid), private.end_enrollment(uuid, date, text, int),
  private.link_guardian(uuid, uuid, text, boolean), private.unlink_guardian(uuid, uuid)
  to authenticated;

revoke all on function
  public.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int),
  public.set_center_membership(uuid, uuid, text, boolean, date, date),
  public.upsert_circle(uuid, uuid, text, text, text, text, jsonb, int, boolean, int),
  public.assign_circle_teacher(uuid, uuid, text, date, date), public.end_circle_teacher(uuid, uuid, date),
  public.upsert_course(uuid, text, text, date, date, text, numeric, int),
  public.update_student(uuid, uuid, date, text, text, int),
  public.enroll_student(uuid, uuid, date, uuid), public.end_enrollment(uuid, date, text, int),
  public.link_guardian(uuid, uuid, text, boolean), public.unlink_guardian(uuid, uuid)
  from public, anon;
grant execute on function
  public.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int),
  public.set_center_membership(uuid, uuid, text, boolean, date, date),
  public.upsert_circle(uuid, uuid, text, text, text, text, jsonb, int, boolean, int),
  public.assign_circle_teacher(uuid, uuid, text, date, date), public.end_circle_teacher(uuid, uuid, date),
  public.upsert_course(uuid, text, text, date, date, text, numeric, int),
  public.update_student(uuid, uuid, date, text, text, int),
  public.enroll_student(uuid, uuid, date, uuid), public.end_enrollment(uuid, date, text, int),
  public.link_guardian(uuid, uuid, text, boolean), public.unlink_guardian(uuid, uuid)
  to authenticated;
