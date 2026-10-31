-- تغيير المستخدم كلمة مروره (POST /api/v1/me/password، مراجعة 2026-10-31): تُنهى جلساته الأخرى كلها وتبقى الحالية.
-- تُستدعى من خادم Next.js (service_role) بعد التحقق من كلمة المرور الحالية وتغييرها. p_keep = session_id من توكن الطلب.

create function private.revoke_other_user_sessions(p_user uuid, p_keep uuid) returns integer
language plpgsql security definer
set search_path = ''
as $$
declare
  n integer := 0;
begin
  if to_regclass('auth.sessions') is not null then
    execute 'delete from auth.sessions where user_id = $1 and ($2 is null or id <> $2)' using p_user, p_keep;
    get diagnostics n = row_count;
  end if;
  return n;
end
$$;

create function public.admin_revoke_other_sessions(p_user uuid, p_keep uuid) returns integer
language sql security invoker
set search_path = ''
as $$ select private.revoke_other_user_sessions(p_user, p_keep) $$;

revoke all on function private.revoke_other_user_sessions(uuid, uuid), public.admin_revoke_other_sessions(uuid, uuid)
  from public, anon, authenticated;
grant execute on function private.revoke_other_user_sessions(uuid, uuid), public.admin_revoke_other_sessions(uuid, uuid)
  to service_role;
