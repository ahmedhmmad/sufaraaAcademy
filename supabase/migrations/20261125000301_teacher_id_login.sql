-- D170 (spec/69، بطلب المالك 2026-11-25): المعلمون في ملف المالك (ids.xlsx) ينتقلون إلى اسم مستخدم = رقم الهوية،
-- ويُحفظ الرقم مشفراً، وتُلزم كلمتهم بالتغيير. يستدعيها مسار داخلي في خادم التطبيق (/api/v1/internal/teacher-ids) بدور الخدمة
-- وحده، لأن التشفير ومفتاحه في خادم Next.js (D29/D82) وكلمة المرور في Auth. المنفّذ مدير عام يُسجَّل في التدقيق.

-- المرشحون: المعلمون النشطون، مع ما هو محجوز من أسماء المستخدمين وبصمات الهوية المطلوبة (للفحص قبل التطبيق)
create function private.teacher_login_candidates(p_usernames text[], p_hashes text[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'full_name', p.full_name, 'phone', p.phone, 'username', p.username,
        'national_id_hash', p.national_id_hash,
        'centers', (select coalesce(jsonb_agg(distinct ce.name), '[]') from public.center_memberships m2
                     join public.centers ce on ce.id = m2.center_id where m2.user_id = p.id and m2.active),
        'global_role', exists (select 1 from public.user_global_roles g where g.user_id = p.id)))
      from public.profiles p
      where p.active and p.account_kind = 'staff'
        and exists (select 1 from public.center_memberships m where m.user_id = p.id and m.role = 'teacher' and m.active)), '[]'),
    'usernames_taken', coalesce((
      select jsonb_object_agg(p.username, p.id) from public.profiles p where p.username = any (p_usernames)), '{}'),
    'hashes_taken', coalesce((
      select jsonb_object_agg(p.national_id_hash, p.id) from public.profiles p
       where p.account_kind = 'staff' and p.national_id_hash = any (p_hashes)), '{}'))
$$;

-- تطبيق معلم واحد: اسم المستخدم = رقم الهوية، والرقم مشفراً، وإلزام تغيير الكلمة. بريد Auth وكلمته يغيّرهما المسار قبلها.
create function private.apply_teacher_login(p_actor uuid, p_user uuid, p_username text, p_token text, p_last4 text, p_hash text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_old text;
begin
  if not exists (select 1 from public.user_global_roles g where g.user_id = p_actor and g.role in ('admin', 'academy_director')) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'actor_not_admin'));
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user and p.active and p.account_kind = 'staff')
     or not exists (select 1 from public.center_memberships m where m.user_id = p_user and m.role = 'teacher' and m.active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_an_active_teacher'));
  end if;
  -- الإدارة مستثناة (D170)
  if exists (select 1 from public.user_global_roles g where g.user_id = p_user) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'has_global_role'));
  end if;
  if p_username is null or p_username !~ '^[a-z0-9._]{4,30}$' or p_username like 'tel.%' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  if p_token is null or p_token !~ '^v1:' or p_last4 !~ '^[0-9A-Z]{1,4}$' or p_hash !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;
  select username into v_old from public.profiles where id = p_user;
  perform private.act_as(p_actor);
  begin
    update public.profiles
       set username = p_username, must_change_password = true,
           national_id_enc = convert_to(p_token, 'UTF8'), national_id_last4 = p_last4, national_id_hash = p_hash
     where id = p_user;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason',
      case when exists (select 1 from public.profiles p where p.username = p_username and p.id <> p_user) then 'username_taken' else 'national_id_taken' end));
  end;
  perform audit.log('teacher_login_from_national_id', 'profiles', p_user::text, null,
                    array['username', 'must_change_password', 'national_id_enc'], jsonb_build_object('old_username', v_old));
  return jsonb_build_object('user_id', p_user, 'username', p_username);
end
$$;

create function public.admin_teacher_login_candidates(p_usernames text[], p_hashes text[]) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_login_candidates(p_usernames, p_hashes) $$;
create function public.admin_apply_teacher_login(p_actor uuid, p_user uuid, p_username text, p_token text, p_last4 text, p_hash text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.apply_teacher_login(p_actor, p_user, p_username, p_token, p_last4, p_hash) $$;

revoke all on function private.teacher_login_candidates(text[], text[]), private.apply_teacher_login(uuid, uuid, text, text, text, text),
  public.admin_teacher_login_candidates(text[], text[]), public.admin_apply_teacher_login(uuid, uuid, text, text, text, text)
  from public, anon, authenticated;
grant execute on function private.teacher_login_candidates(text[], text[]), private.apply_teacher_login(uuid, uuid, text, text, text, text),
  public.admin_teacher_login_candidates(text[], text[]), public.admin_apply_teacher_login(uuid, uuid, text, text, text, text)
  to service_role;
