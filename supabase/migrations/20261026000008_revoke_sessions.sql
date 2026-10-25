-- 08: إلغاء جلسات مستخدم (تعطيل الحساب وإعادة تعيين كلمة المرور، spec/11 §4 و §6)
-- حذف صفوف auth.sessions يبطل رموز التحديث (refresh tokens). رموز الوصول القائمة تنتهي خلال ساعة،
-- لكن RLS ترفض الحساب المعطل فوراً (profiles.active)، وكلمة المرور المؤقتة تمنع الكتابة (must_change_password).

create function private.revoke_user_sessions(p_user uuid) returns integer
language plpgsql security definer
set search_path = ''
as $$
declare
  n integer := 0;
begin
  if to_regclass('auth.sessions') is not null then
    execute 'delete from auth.sessions where user_id = $1' using p_user;
    get diagnostics n = row_count;
  end if;
  return n;
end
$$;

create function public.admin_revoke_sessions(p_user uuid) returns integer
language sql security invoker
set search_path = ''
as $$ select private.revoke_user_sessions(p_user) $$;

revoke all on function private.revoke_user_sessions(uuid), public.admin_revoke_sessions(uuid)
  from public, anon, authenticated;
grant execute on function private.revoke_user_sessions(uuid), public.admin_revoke_sessions(uuid)
  to service_role;
