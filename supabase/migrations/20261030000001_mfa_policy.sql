-- D51: سياسة المصادقة الثنائية قابلة للتفعيل والتعطيل من المدير (تعدِّل شرط D12 بقرار موثق).
-- الافتراضي: مفعَّلة (السلوك السابق كما هو). التعطيل يرفع شرط aal2 عن الصلاحيات الحساسة لحاملي الأدوار العامة
-- ويوقف إجبارهم على تسجيل MFA؛ ومن سجّل عاملاً بنفسه يبقى حسابه محمياً به.
-- التغيير لا يتم إلا عبر set_mfa_enforcement بصلاحية settings.manage (حساسة: تتطلب aal2 وهي السياسة نفسها مفعّلة).

create table public.app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.app_settings enable row level security;
alter table public.app_settings force row level security;
revoke all on public.app_settings from anon, authenticated;
create trigger trg_audit after insert or update or delete on public.app_settings
  for each row execute function private.audit_row();

insert into public.app_settings (key, value) values ('mfa_enforced', jsonb_build_object('enabled', true));

create function private.mfa_enforced() returns boolean
language sql stable security definer
set search_path = ''
as $$
  select coalesce((select (s.value ->> 'enabled')::boolean from public.app_settings s where s.key = 'mfa_enforced'), true)
$$;
revoke all on function private.mfa_enforced() from public, anon;
grant execute on function private.mfa_enforced() to authenticated, service_role;

-- شرط aal2 يُطبَّق فقط حين تكون السياسة مفعَّلة
create or replace function private.has_permission_for(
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
  if not exists (
    select 1 from public.profiles where id = p_actor and active and not must_change_password
  ) then
    return false;
  end if;

  select pm.sensitive into v_sensitive from public.permissions pm where pm.code = p_perm;
  if v_sensitive is null then
    return false;
  end if;

  if v_sensitive
     and private.mfa_enforced()
     and exists (select 1 from public.user_global_roles ur where ur.user_id = p_actor)
     and coalesce(p_aal, 'aal1') <> 'aal2' then
    return false;
  end if;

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

-- me(): mfa_required يتبع السياسة
create or replace function public.me() returns jsonb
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
    'mfa_required', private.mfa_enforced()
      and exists (select 1 from public.user_global_roles ur where ur.user_id = (select auth.uid())),
    'aal', (select auth.jwt() ->> 'aal')
  )
$$;

-- القراءة: لمن يملك settings.manage
create function public.get_security_policy() returns jsonb
language plpgsql stable security invoker
set search_path = ''
as $$
declare
  v public.app_settings;
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  select * into v from private.app_settings_row('mfa_enforced');
  return jsonb_build_object(
    'mfa_enforced', private.mfa_enforced(),
    'reason', v.value ->> 'reason',
    'updated_at', v.updated_at,
    'updated_by', v.updated_by);
end
$$;

create function private.app_settings_row(p_key text) returns public.app_settings
language sql stable security definer
set search_path = ''
as $$ select * from public.app_settings where key = p_key $$;
revoke all on function private.app_settings_row(text) from public, anon;
grant execute on function private.app_settings_row(text) to authenticated;

create function private.set_mfa_enforcement(p_enabled boolean, p_reason text) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  if p_enabled is null or char_length(btrim(coalesce(p_reason, ''))) < 5 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;

  update public.app_settings
     set value = jsonb_build_object('enabled', p_enabled, 'reason', btrim(p_reason)),
         updated_at = now(), updated_by = v_actor
   where key = 'mfa_enforced';

  perform audit.log('mfa_policy_changed', 'app_settings', 'mfa_enforced', null,
                    array['enabled'], jsonb_build_object('enabled', p_enabled));
  return jsonb_build_object('mfa_enforced', p_enabled);
end
$$;
revoke all on function private.set_mfa_enforcement(boolean, text) from public, anon;
grant execute on function private.set_mfa_enforcement(boolean, text) to authenticated;

create function public.set_mfa_enforcement(p_enabled boolean, p_reason text) returns jsonb
language sql volatile security invoker
set search_path = ''
as $$ select private.set_mfa_enforcement(p_enabled, p_reason) $$;

revoke all on function public.get_security_policy() from public, anon;
revoke all on function public.set_mfa_enforcement(boolean, text) from public, anon;
grant execute on function public.get_security_policy() to authenticated;
grant execute on function public.set_mfa_enforcement(boolean, text) to authenticated;
