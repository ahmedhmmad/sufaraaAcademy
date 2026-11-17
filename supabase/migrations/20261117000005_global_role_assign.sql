-- D111: منح الدور العام لموظف قائم وسحبه من الواجهة (رئيس قسم التحفيظ، مدير قسم الدورات، وغيرهما).
-- الصلاحية roles.assign_global (المدير والمشرف العام والسكرتير)، وقواعد الرتبة كما في إنشاء الحساب:
-- لا يمنح أحد دوراً أعلى من رتبته، ولا يعدّل أدوار نفسه، ولا يُمنح الدور لغير حساب طاقم، ولا يُسحب آخر مدير.

create function private.set_global_role(p_user uuid, p_role text, p_grant boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_rank int;
  v_role_rank int;
begin
  if not private.has_permission('roles.assign_global', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'roles.assign_global'));
  end if;
  if p_role not in ('admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('role')));
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then perform private.raise_error('not_found'); end if;
  if p_user = v_actor then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'roles.assign_global', 'reason', 'self_role_change'));
  end if;
  if p_grant and not exists (select 1 from public.profiles p where p.id = p_user and p.account_kind = 'staff') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'not_staff'));
  end if;

  -- الرتبة: المدير 5، المشرف العام 4، السكرتير 3، وغيرها 2
  v_rank := private.user_rank(v_actor);
  v_role_rank := case p_role when 'admin' then 5 when 'general_supervisor' then 4 when 'secretary' then 3 else 2 end;
  if v_rank < 5 and (v_role_rank >= v_rank or private.user_rank(p_user) >= v_rank) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'roles.assign_global', 'reason', 'forbidden:rank'));
  end if;

  if p_grant then
    insert into public.user_global_roles (user_id, role, granted_by) values (p_user, p_role, v_actor)
    on conflict do nothing;
  else
    if p_role = 'admin' and (select count(*) from public.user_global_roles where role = 'admin') <= 1
       and exists (select 1 from public.user_global_roles where user_id = p_user and role = 'admin') then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'last_admin'));
    end if;
    delete from public.user_global_roles where user_id = p_user and role = p_role;
  end if;
  return jsonb_build_object('user_id', p_user,
    'roles', coalesce((select jsonb_agg(role order by role) from public.user_global_roles where user_id = p_user), '[]'::jsonb));
end
$$;
create function public.set_global_role(p_user uuid, p_role text, p_grant boolean) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_global_role(p_user, p_role, p_grant) $$;

revoke all on function private.set_global_role(uuid, text, boolean), public.set_global_role(uuid, text, boolean) from public, anon;
grant execute on function private.set_global_role(uuid, text, boolean), public.set_global_role(uuid, text, boolean) to authenticated;
