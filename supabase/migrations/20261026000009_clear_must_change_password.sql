-- 09: مسح علم must_change_password بعد تغيير كلمة المرور فعلاً.
-- لا يُعرَّض للمستخدم: يستدعيه خادم Next.js (service_role) بعد أن يغيّر الكلمة في Auth بنفسه،
-- فلا يستطيع أحد مسح العلم دون تغيير حقيقي.

create function private.clear_must_change_password(p_user uuid) returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  perform private.act_as(p_user);
  update public.profiles set must_change_password = false where id = p_user and must_change_password;
end
$$;

create function public.admin_clear_must_change_password(p_user uuid) returns void
language sql security invoker
set search_path = ''
as $$ select private.clear_must_change_password(p_user) $$;

revoke all on function private.clear_must_change_password(uuid), public.admin_clear_must_change_password(uuid)
  from public, anon, authenticated;
grant execute on function private.clear_must_change_password(uuid), public.admin_clear_must_change_password(uuid)
  to service_role;
