-- spec/125: صفات المعلمين دفعة واحدة لقائمة الطاقم (الشارة والتصفية)، بصلاحية teaching_kinds نفسها
create function private.teaching_kinds_list(p_users uuid[]) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_all boolean;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  v_all := private.has_permission('staff.read', null);
  return coalesce((
    select jsonb_object_agg(u.id, private.teaching_kinds_of(u.id))
      from (select distinct unnest(coalesce(p_users, '{}')) as id) u
     where exists (select 1 from public.center_memberships m where m.user_id = u.id and m.active and m.role = 'teacher')
       and (v_all or u.id = (select auth.uid()) or private.shares_center_with(u.id, 'staff.read'))), '{}'::jsonb);
end
$$;

create function public.teaching_kinds_list(p_users uuid[]) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.teaching_kinds_list(p_users) $$;

revoke all on function private.teaching_kinds_list(uuid[]), public.teaching_kinds_list(uuid[]) from public, anon;
grant execute on function private.teaching_kinds_list(uuid[]), public.teaching_kinds_list(uuid[]) to authenticated;
notify pgrst, 'reload schema';
