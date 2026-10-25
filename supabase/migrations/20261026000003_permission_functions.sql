-- 03: دوال الصلاحيات المركزية (spec/04 §2، الخطة 3.1 و 3.3)
-- الأدوار تُقرأ من الجداول في كل طلب، لا من JWT claims ولا user_metadata (D2).
-- الاستثناء الوحيد من الـ JWT هو مستوى المصادقة aal (للتحقق من MFA).

create function private.current_user_active() returns boolean
language sql stable security definer
set search_path = ''
as $$
  select coalesce((select p.active from public.profiles p where p.id = (select auth.uid())), false)
$$;

-- النسخة العامة: تقبل الفاعل ومستوى المصادقة صراحة، فيُعاد استخدامها عند حجز رموز
-- التفويض في Admin API (انظر 20261026000007).
-- p_center = NULL يعني فحصاً على مستوى الأكاديمية: لا يمر إلا دور عام أو منحة بلا مركز.
-- p_circle_type ('hifz' | 'course') يُمرَّر لمن يفحص صلاحية مقيدة بنوع الحلقة (h أو c).
create function private.has_permission_for(
  p_actor uuid, p_perm text, p_center uuid, p_aal text default null, p_circle_type text default null
) returns boolean
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_sensitive boolean;
begin
  if p_actor is null then
    return false;
  end if;
  -- حساب معطل، أو بكلمة مرور مؤقتة لم تُغيَّر بعد: لا صلاحيات (spec/11 §3)
  if not exists (
    select 1 from public.profiles where id = p_actor and active and not must_change_password
  ) then
    return false;
  end if;

  select pm.sensitive into v_sensitive from public.permissions pm where pm.code = p_perm;
  if v_sensitive is null then
    return false;  -- صلاحية غير معرَّفة: رفض
  end if;

  -- MFA: كل الأدوار العامة مُلزمة بـ aal2 للصلاحيات الحساسة (D12)
  if v_sensitive
     and exists (select 1 from public.user_global_roles ur where ur.user_id = p_actor)
     and coalesce(p_aal, 'aal1') <> 'aal2' then
    return false;
  end if;

  -- 1) دور عام
  if exists (
    select 1
    from public.user_global_roles ur
    join public.role_permissions rp
      on rp.role = ur.role and rp.permission = p_perm and rp.scope = 'global'
    where ur.user_id = p_actor
      and (rp.qualifier is null or rp.qualifier = p_circle_type)
  ) then
    return true;
  end if;

  -- 2) عضوية مركز نشطة
  if p_center is not null and exists (
    select 1
    from public.center_memberships m
    join public.role_permissions rp
      on rp.role = m.role and rp.permission = p_perm and rp.scope = 'center'
    join public.centers c on c.id = m.center_id
    where m.user_id = p_actor
      and m.center_id = p_center
      and m.active
      and m.valid_from <= current_date
      and (m.valid_to is null or m.valid_to >= current_date)
      and c.active
      and (rp.qualifier is null or rp.qualifier = p_circle_type)
      and (rp.requires_setting is null or c.settings ->> rp.requires_setting = 'true')
  ) then
    return true;
  end if;

  -- 3) منحة فردية سارية
  if exists (
    select 1
    from public.user_permission_grants g
    where g.user_id = p_actor
      and g.permission = p_perm
      and g.revoked_at is null
      and (g.expires_at is null or g.expires_at > now())
      and (g.center_id is null or g.center_id = p_center)
  ) then
    return true;
  end if;

  return false;
end
$$;

-- النسخة التي تستخدمها سياسات RLS و RPC: الفاعل والمستوى من الجلسة
create function private.has_permission(p_perm text, p_center uuid, p_circle_type text default null)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select private.has_permission_for(
    (select auth.uid()), p_perm, p_center, (select auth.jwt() ->> 'aal'), p_circle_type)
$$;

-- المراكز التي يملك فيها المستخدم الصلاحية (لقراءة القوائم)
create function private.my_center_ids(p_perm text) returns setof uuid
language sql stable security definer
set search_path = ''
as $$
  select c.id from public.centers c where private.has_permission(p_perm, c.id)
$$;

-- هل يشترك المستخدم الحالي مع هذا الشخص في مركز يملك فيه الصلاحية؟
create function private.shares_center_with(p_person uuid, p_perm text) returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.center_memberships m
    where m.user_id = p_person and m.active and private.has_permission(p_perm, m.center_id))
$$;

-- الصلاحيات الفعلية (للعرض في العميل فقط؛ الخادم يفحص دائماً بنفسه)
create function private.my_effective_permissions() returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(distinct jsonb_build_object('permission', t.permission, 'center_id', t.center_id)), '[]'::jsonb)
  from (
    select rp.permission, null::uuid as center_id
    from public.user_global_roles ur
    join public.role_permissions rp on rp.role = ur.role and rp.scope = 'global'
    where ur.user_id = (select auth.uid())
    union all
    select rp.permission, m.center_id
    from public.center_memberships m
    join public.centers c on c.id = m.center_id and c.active
    join public.role_permissions rp on rp.role = m.role and rp.scope = 'center'
    where m.user_id = (select auth.uid()) and m.active
      and m.valid_from <= current_date and (m.valid_to is null or m.valid_to >= current_date)
      and (rp.requires_setting is null or c.settings ->> rp.requires_setting = 'true')
    union all
    select g.permission, g.center_id
    from public.user_permission_grants g
    where g.user_id = (select auth.uid()) and g.revoked_at is null
      and (g.expires_at is null or g.expires_at > now())
  ) t
$$;

-- me(): ملف المستخدم الحالي وأدواره (SECURITY INVOKER: يمر بـ RLS)
create function public.me() returns jsonb
language sql stable security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'profile', (
      select jsonb_build_object(
        'id', p.id, 'full_name', p.full_name, 'username', p.username, 'phone', p.phone,
        'email', p.email, 'gender', p.gender, 'active', p.active,
        'must_change_password', p.must_change_password)
      from public.profiles p where p.id = (select auth.uid())),
    'global_roles', coalesce((
      select jsonb_agg(ur.role order by ur.role)
      from public.user_global_roles ur where ur.user_id = (select auth.uid())), '[]'::jsonb),
    'memberships', coalesce((
      select jsonb_agg(jsonb_build_object('center_id', m.center_id, 'role', m.role))
      from public.center_memberships m where m.user_id = (select auth.uid()) and m.active), '[]'::jsonb),
    'effective_permissions', private.my_effective_permissions(),
    'mfa_required', exists (select 1 from public.user_global_roles ur where ur.user_id = (select auth.uid())),
    'aal', (select auth.jwt() ->> 'aal')
  )
$$;
revoke all on function public.me() from public, anon;
grant execute on function public.me() to authenticated;

-- الامتيازات على دوال private: فقط ما تحتاجه سياسات RLS
revoke all on function private.current_user_active() from public, anon;
revoke all on function private.has_permission_for(uuid, text, uuid, text, text) from public, anon, authenticated;
revoke all on function private.has_permission(text, uuid, text) from public, anon;
revoke all on function private.my_center_ids(text) from public, anon;
revoke all on function private.shares_center_with(uuid, text) from public, anon;
revoke all on function private.my_effective_permissions() from public, anon;
grant execute on function private.current_user_active() to authenticated;
grant execute on function private.has_permission(text, uuid, text) to authenticated;
grant execute on function private.my_center_ids(text) to authenticated;
grant execute on function private.shares_center_with(uuid, text) to authenticated;
grant execute on function private.my_effective_permissions() to authenticated;
grant execute on function private.has_permission_for(uuid, text, uuid, text, text) to service_role;
