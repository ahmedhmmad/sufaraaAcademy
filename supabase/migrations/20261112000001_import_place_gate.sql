-- مراجعة 2026-11-12: import_place_in_circle كانت تبحث عن الحلقة واسم المستخدم قبل أي فحص صلاحية،
-- فيستطيع أي مستخدم مسجَّل أن يستدلّ على وجود اسم دخول أو تسجيله في حلقة مركز لا يديره.
-- الآن تُفحص الصلاحية على المركز أولاً (تسجيل الطلاب أو إدارة الحلقات، بأي نوع حلقة)، وتبقى فحوص
-- enroll_student وassign_circle_teacher كما هي.

create or replace function private.import_place_in_circle(p_center uuid, p_username text, p_circle text, p_start date default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  p public.profiles;
  v_student uuid;
begin
  if not exists (
    select 1 from unnest(array['enrollments.manage', 'circles.manage']) perm, unnest(array[null, 'hifz', 'course']) t
     where private.has_permission(perm, p_center, t)
  ) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'enrollments.manage'));
  end if;
  if p_start is not null and (p_start > current_date or p_start < current_date - 366) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date')));
  end if;
  select * into c from public.circles
   where center_id = p_center and active and lower(regexp_replace(btrim(name), '\s+', ' ', 'g')) = lower(regexp_replace(btrim(p_circle), '\s+', ' ', 'g'));
  if not found then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_in_center')); end if;
  select * into p from public.profiles where username = lower(btrim(p_username));
  if not found then perform private.raise_error('not_found'); end if;
  select id into v_student from public.students where profile_id = p.id;
  if v_student is not null then
    if exists (select 1 from public.enrollments where student_id = v_student and circle_id = c.id and status = 'active') then
      return jsonb_build_object('circle', c.name, 'already', true);
    end if;
    return private.enroll_student(v_student, c.id, p_start, null) || jsonb_build_object('circle', c.name);
  end if;
  if exists (select 1 from public.circle_teachers where circle_id = c.id and user_id = p.id and valid_to is null) then
    return jsonb_build_object('circle', c.name, 'already', true);
  end if;
  return private.assign_circle_teacher(c.id, p.id,
           case when exists (select 1 from public.circle_teachers where circle_id = c.id and kind = 'main' and valid_to is null) then 'assistant' else 'main' end,
           p_start, null) || jsonb_build_object('circle', c.name);
end
$$;
