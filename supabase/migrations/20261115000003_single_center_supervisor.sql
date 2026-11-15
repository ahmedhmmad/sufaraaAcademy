-- D101: لمركز مشرف واحد فقط، والتعيين الجديد يحلّ محل السابق، وتنتقل للمشرف كل صلاحيات المركز (بلا مفتاح D4؛ الصلاحيات في 20261115000002).

-- (1) بيانات قائمة: أكثر من مشرف نشط في مركز ← يبقى الأحدث تعييناً (valid_from ثم created_at) وتُنهى عضويات الباقين.
--     التغيير مدقَّق بـ trigger التدقيق على center_memberships كأي تعديل.
update public.center_memberships m
set active = false, valid_to = greatest(m.valid_from, current_date)
where m.role = 'center_supervisor' and m.active
  and m.id <> (
    select m2.id from public.center_memberships m2
    where m2.center_id = m.center_id and m2.role = 'center_supervisor' and m2.active
    order by m2.valid_from desc, m2.created_at desc, m2.id desc limit 1);

create unique index center_memberships_one_supervisor
  on public.center_memberships (center_id) where role = 'center_supervisor' and active;

-- (2) set_center_membership: إضافة مشرف ثانٍ نشط ترفض بسبب واضح (الاستبدال عبر appoint_center_supervisor)
create or replace function private.set_center_membership(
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
    exception
      when check_violation then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('valid_from', 'valid_to')));
      when unique_violation then
        -- الفهرس الفريد الوحيد الممكن هنا: مشرف نشط آخر للمركز
        perform private.raise_error('conflict', jsonb_build_object('reason', 'center_already_has_supervisor'));
    end;
  end if;
  return to_jsonb(m);
end
$$;

-- (3) تعيين مشرف المركز: يحلّ محل المشرف الحالي (إن وُجد) في عملية واحدة
create function private.appoint_center_supervisor(p_center uuid, p_user uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.centers;
  m public.center_memberships;
  v_today date;
  v_replaced uuid[];
begin
  select * into c from public.centers where id = p_center for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('centers.assign_supervisor', p_center);
  if not c.active then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
  end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then
    perform private.raise_error('not_found');
  end if;
  if not exists (select 1 from public.profiles where id = p_user and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'supervisor_must_be_active'));
  end if;
  v_today := private.center_today(p_center);

  -- هو المشرف الحالي: لا تغيير
  select * into m from public.center_memberships
  where center_id = p_center and role = 'center_supervisor' and active and user_id = p_user;
  if found then
    return jsonb_build_object('center_id', p_center, 'supervisor_id', p_user, 'replaced', '[]'::jsonb, 'changed', false);
  end if;

  -- إنهاء المشرف الحالي
  with ended as (
    update public.center_memberships
    set active = false, valid_to = greatest(valid_from, v_today)
    where center_id = p_center and role = 'center_supervisor' and active
    returning user_id)
  select coalesce(array_agg(user_id), '{}') into v_replaced from ended;

  insert into public.center_memberships (user_id, center_id, role, valid_from)
  values (p_user, p_center, 'center_supervisor', v_today) returning * into m;
  return jsonb_build_object('center_id', p_center, 'supervisor_id', p_user, 'replaced', to_jsonb(v_replaced), 'changed', true);
end
$$;

create function public.appoint_center_supervisor(p_center uuid, p_user uuid)
returns jsonb language sql security invoker set search_path = '' as $$ select private.appoint_center_supervisor(p_center, p_user) $$;

revoke all on function
  private.appoint_center_supervisor(uuid, uuid), public.appoint_center_supervisor(uuid, uuid)
  from public, anon, authenticated;
grant execute on function
  private.appoint_center_supervisor(uuid, uuid), public.appoint_center_supervisor(uuid, uuid)
  to authenticated;
