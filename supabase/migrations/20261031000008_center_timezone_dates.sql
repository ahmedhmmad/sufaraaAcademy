-- التواريخ التشغيلية بتوقيت المركز (الافتراض أ1) في فحوص الصلاحية (مراجعة 2026-10-31):
-- كانت سريان العضوية (valid_from/valid_to) وتكليف المعلم بالحلقة تُقارن بـ current_date (توقيت جلسة القاعدة، UTC)؛
-- فمركز في UTC+3 تبدأ فيه عضوية «اليوم» لا تعمل حتى منتصف الليل UTC، وتنتهي متأخرة. الآن: التاريخ المحلي للمركز.
-- (has_permission_for كما في D77 دون شرط aal2، مع تغيير التاريخ فقط)

create or replace function private.has_permission_for(
  p_actor uuid, p_perm text, p_center uuid, p_aal text default null, p_circle_type text default null
) returns boolean
language plpgsql stable security definer
set search_path = ''
as $$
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

  if not exists (select 1 from public.permissions pm where pm.code = p_perm) then
    return false;  -- صلاحية غير معرَّفة: رفض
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
      and m.valid_from <= (now() at time zone c.timezone)::date
      and (m.valid_to is null or m.valid_to >= (now() at time zone c.timezone)::date)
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

create or replace function private.my_effective_permissions() returns jsonb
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
      and m.valid_from <= (now() at time zone c.timezone)::date
      and (m.valid_to is null or m.valid_to >= (now() at time zone c.timezone)::date)
      and (rp.requires_setting is null or c.settings ->> rp.requires_setting = 'true')
    union all
    select g.permission, g.center_id
    from public.user_permission_grants g
    where g.user_id = (select auth.uid()) and g.revoked_at is null
      and (g.expires_at is null or g.expires_at > now())
  ) t
$$;

create or replace function private.teaches_circle_for(p_actor uuid, p_circle uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1
    from public.circle_teachers ct
    join public.circles c on c.id = ct.circle_id
    join public.centers ce on ce.id = c.center_id
    join public.center_memberships m on m.user_id = ct.user_id and m.center_id = c.center_id and m.role = 'teacher' and m.active
    where ct.circle_id = p_circle and ct.user_id = p_actor
      and ct.valid_from <= (now() at time zone ce.timezone)::date
      and (ct.valid_to is null or ct.valid_to >= (now() at time zone ce.timezone)::date)
      and c.active)
$$;

create or replace function private.staff_center_ids(p_user uuid) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select m.center_id from public.center_memberships m
  join public.centers c on c.id = m.center_id
  where m.user_id = p_user and m.active
    and m.valid_from <= (now() at time zone c.timezone)::date
    and (m.valid_to is null or m.valid_to >= (now() at time zone c.timezone)::date)
$$;
