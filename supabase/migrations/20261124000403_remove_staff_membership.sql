-- إزالة عضوية معلم/موظف من مركز (D166): تنتهي عضويته وإسناده لحلقات ذلك المركز بتاريخ اليوم، ويبقى حسابه ومنصبه العام.
-- لا يُزال مشرف المركز من هنا (يُستبدل من صفحة المركز)، ولا يزيل المرء نفسه.
create function private.remove_staff_from_center(p_user uuid, p_center uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if p_user = (select auth.uid()) then perform private.raise_error('forbidden'); end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then perform private.raise_error('not_found'); end if;
  perform private.require_perm('staff.manage', p_center);
  if exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_center and role = 'center_supervisor' and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'supervisor_must_be_replaced_first'));
  end if;
  if not exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_center and active and role in ('teacher', 'staff')) then
    perform private.raise_error('not_found');
  end if;
  update public.circle_teachers t set valid_to = greatest(t.valid_from, current_date)
  from public.circles c
  where t.circle_id = c.id and c.center_id = p_center and t.user_id = p_user and t.valid_to is null;
  update public.center_memberships set active = false, valid_to = greatest(valid_from, current_date)
  where user_id = p_user and center_id = p_center and active and role in ('teacher', 'staff');
  perform audit.log('staff_removed_from_center', 'center_memberships', p_user::text, p_center, null, jsonb_build_object('user', p_user));
  return jsonb_build_object('user_id', p_user, 'center_id', p_center);
end
$$;

create function public.remove_staff_from_center(p_user uuid, p_center uuid)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.remove_staff_from_center(p_user, p_center) $$;

revoke all on function private.remove_staff_from_center(uuid, uuid) from public, anon, authenticated;
revoke all on function public.remove_staff_from_center(uuid, uuid) from public, anon;
grant execute on function public.remove_staff_from_center(uuid, uuid) to authenticated;
grant execute on function private.remove_staff_from_center(uuid, uuid) to authenticated;
