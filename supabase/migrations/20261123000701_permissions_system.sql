-- D160: نظام الصلاحيات في شاشة مدير النظام ومدير الأكاديمية (طلب المالك 2026-11-23).
-- طبقة فوق المصفوفة المولَّدة من permissions.yaml لا تعدّلها (فالبذور اللاحقة لا تمحوها):
--   1) role_permission_overrides: منح صلاحية لدور أو سحبها منه.
--   2) user_permission_denials: سحب صلاحية من مستخدم بعينه (المنح الفردي في user_permission_grants القائم).
--   3) role_hidden_screens و user_screen_overrides: إظهار الشاشات وإخفاؤها (عرض وتنقل فقط؛ الفرض بالصلاحيات).
-- يديرها من له دور عام «مدير النظام» أو «مدير الأكاديمية» فقط. دور «مدير النظام» نفسه لا يُعدَّل (لا إقفال للنظام).

-- ---------------------------------------------------------------- الجداول
create table public.role_permission_overrides (
  role text not null check (role in (
    'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant',
    'center_supervisor', 'teacher')),
  permission text not null references public.permissions (code),
  mode text not null check (mode in ('grant', 'revoke')),
  scope text check (scope in ('global', 'center')),
  note text,
  updated_by uuid not null,
  updated_at timestamptz not null default now(),
  primary key (role, permission),
  check ((mode = 'grant') = (scope is not null))
);

create table public.user_permission_denials (
  user_id uuid not null references public.profiles (id),
  permission text not null references public.permissions (code),
  reason text,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  primary key (user_id, permission)
);

-- كتالوج الشاشات (يطابق lib/screens.ts)
create function private.screen_codes() returns text[]
language sql immutable set search_path = ''
as $$ select array['centers', 'students', 'staff', 'exams', 'certificates', 'reports', 'requests', 'finance',
                   'correspondence', 'archive', 'import', 'sync', 'settings'] $$;

create table public.role_hidden_screens (
  role text not null check (role in (
    'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant',
    'center_supervisor', 'teacher', 'student', 'guardian')),
  screen text not null check (screen = any (private.screen_codes())),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  primary key (role, screen)
);

create table public.user_screen_overrides (
  user_id uuid not null references public.profiles (id),
  screen text not null check (screen = any (private.screen_codes())),
  hidden boolean not null,
  updated_by uuid not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, screen)
);

-- D159 ينتقل إلى الجدول: السكرتير العام لا يرى شاشة الطلاب
insert into public.role_hidden_screens (role, screen) values ('secretary', 'students');

-- ---------------------------------------------------------------- الصلاحيات الفعلية للأدوار
-- المصفوفة المولَّدة ناقص المسحوب، وزائد الممنوح (ما لم يكن في المصفوفة أصلاً)
create view private.role_permissions_eff as
  select rp.role, rp.permission, rp.scope, rp.qualifier, rp.condition, rp.requires_setting
  from public.role_permissions rp
  where not exists (select 1 from public.role_permission_overrides o
                    where o.role = rp.role and o.permission = rp.permission and o.mode = 'revoke')
  union all
  select o.role, o.permission, o.scope, null::text, null::text, null::text
  from public.role_permission_overrides o
  where o.mode = 'grant'
    and not exists (select 1 from public.role_permissions rp where rp.role = o.role and rp.permission = o.permission);

create or replace function private.role_scope_allows(p_role text, p_perm text, p_scope text) returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from private.role_permissions_eff where role = p_role and permission = p_perm and scope = p_scope) $$;

-- كما في 20261031000008 مع: السحب الفردي أولاً، والأدوار من role_permissions_eff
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
  if not exists (
    select 1 from public.profiles where id = p_actor and active and not must_change_password
  ) then
    return false;
  end if;

  if not exists (select 1 from public.permissions pm where pm.code = p_perm) then
    return false;
  end if;

  -- D160: صلاحية مسحوبة من هذا المستخدم بعينه لا تُمنح بأي طريق
  if exists (select 1 from public.user_permission_denials d where d.user_id = p_actor and d.permission = p_perm) then
    return false;
  end if;

  if exists (
    select 1
    from public.user_global_roles ur
    join private.role_permissions_eff rp
      on rp.role = ur.role and rp.permission = p_perm and rp.scope = 'global'
    where ur.user_id = p_actor
      and (rp.qualifier is null or rp.qualifier = p_circle_type)
  ) then
    return true;
  end if;

  if p_center is not null and exists (
    select 1
    from public.center_memberships m
    join private.role_permissions_eff rp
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

-- الصلاحيات الفعلية لأي مستخدم (للعرض: شاشة الصلاحيات و me())
create function private.effective_permissions_of(p_user uuid) returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(distinct jsonb_build_object('permission', t.permission, 'center_id', t.center_id)), '[]'::jsonb)
  from (
    select rp.permission, null::uuid as center_id
    from public.user_global_roles ur
    join private.role_permissions_eff rp on rp.role = ur.role and rp.scope = 'global'
    where ur.user_id = p_user
    union all
    select rp.permission, m.center_id
    from public.center_memberships m
    join public.centers c on c.id = m.center_id and c.active
    join private.role_permissions_eff rp on rp.role = m.role and rp.scope = 'center'
    where m.user_id = p_user and m.active
      and m.valid_from <= (now() at time zone c.timezone)::date
      and (m.valid_to is null or m.valid_to >= (now() at time zone c.timezone)::date)
      and (rp.requires_setting is null or c.settings ->> rp.requires_setting = 'true')
    union all
    select g.permission, g.center_id
    from public.user_permission_grants g
    where g.user_id = p_user and g.revoked_at is null
      and (g.expires_at is null or g.expires_at > now())
  ) t
  where not exists (select 1 from public.user_permission_denials d where d.user_id = p_user and d.permission = t.permission)
$$;

create or replace function private.my_effective_permissions() returns jsonb
language sql stable security definer
set search_path = ''
as $$ select private.effective_permissions_of((select auth.uid())) $$;

-- قواعد الشاشات للمستخدم: ما يخفيه كل دور من أدواره، واستثناءاته الفردية (يحسبها lib/me.ts)
create function private.screen_rules_of(p_user uuid) returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'role_hidden_screens', coalesce((
      select jsonb_object_agg(r.role, coalesce((
        select jsonb_agg(h.screen order by h.screen) from public.role_hidden_screens h where h.role = r.role), '[]'::jsonb))
      from (
        select ur.role from public.user_global_roles ur where ur.user_id = p_user
        union
        select m.role from public.center_memberships m where m.user_id = p_user and m.active
      ) r), '{}'::jsonb),
    'user_screens', coalesce((
      select jsonb_object_agg(o.screen, o.hidden) from public.user_screen_overrides o where o.user_id = p_user), '{}'::jsonb))
$$;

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
  ) || private.screen_rules_of((select auth.uid()))
$$;

-- ---------------------------------------------------------------- من يدير الصلاحيات
create function private.is_permissions_manager() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.actor_ok((select auth.uid()))
     and exists (select 1 from public.user_global_roles r
                 where r.user_id = (select auth.uid()) and r.role in ('admin', 'academy_director'))
$$;

create function private.require_permissions_manager() returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.is_permissions_manager() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'permissions.manage'));
  end if;
end
$$;

-- ---------------------------------------------------------------- RLS: القراءة للمدير وصاحب الصف، والكتابة بالدوال فقط
alter table public.role_permission_overrides enable row level security;
alter table public.role_permission_overrides force row level security;
alter table public.user_permission_denials enable row level security;
alter table public.user_permission_denials force row level security;
alter table public.role_hidden_screens enable row level security;
alter table public.role_hidden_screens force row level security;
alter table public.user_screen_overrides enable row level security;
alter table public.user_screen_overrides force row level security;

create policy role_permission_overrides_select on public.role_permission_overrides for select to authenticated
  using (private.current_user_active());
create policy user_permission_denials_select on public.user_permission_denials for select to authenticated
  using (private.current_user_active() and (user_id = (select auth.uid()) or private.is_permissions_manager()));
create policy role_hidden_screens_select on public.role_hidden_screens for select to authenticated
  using (private.current_user_active());
create policy user_screen_overrides_select on public.user_screen_overrides for select to authenticated
  using (private.current_user_active() and (user_id = (select auth.uid()) or private.is_permissions_manager()));

grant select on public.role_permission_overrides, public.user_permission_denials,
  public.role_hidden_screens, public.user_screen_overrides to authenticated;

create trigger trg_audit after insert or update or delete on public.role_permission_overrides
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.user_permission_denials
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.role_hidden_screens
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.user_screen_overrides
  for each row execute function private.audit_row();

-- ---------------------------------------------------------------- دوال الإدارة
-- صلاحية دور: 'default' (كما في المصفوفة) | 'grant' | 'revoke'
create function private.set_role_permission(p_role text, p_perm text, p_state text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_base boolean;
  v_scope text;
begin
  perform private.require_permissions_manager();
  if p_role not in ('academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor',
                    'accountant', 'center_supervisor', 'teacher') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_role_not_editable'));
  end if;
  if not exists (select 1 from public.permissions where code = p_perm) then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_unknown_permission'));
  end if;
  if p_state not in ('default', 'grant', 'revoke') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_bad_state'));
  end if;
  v_base := exists (select 1 from public.role_permissions where role = p_role and permission = p_perm);
  -- المنح للمعلم يعني نطاق المركز كله: لا يُمنح من هنا (منحة فردية لمعلم بعينه بدلاً منه)
  if p_state = 'grant' and not v_base and p_role = 'teacher' then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_teacher_grant'));
  end if;

  if p_state = 'default' or (p_state = 'grant' and v_base) or (p_state = 'revoke' and not v_base) then
    delete from public.role_permission_overrides where role = p_role and permission = p_perm;
  else
    v_scope := case when p_state = 'grant'
                    then case when p_role = 'center_supervisor' then 'center' else 'global' end end;
    insert into public.role_permission_overrides (role, permission, mode, scope, note, updated_by)
    values (p_role, p_perm, p_state, v_scope, nullif(trim(p_note), ''), (select auth.uid()))
    on conflict (role, permission) do update
      set mode = excluded.mode, scope = excluded.scope, note = excluded.note,
          updated_by = excluded.updated_by, updated_at = now();
  end if;
  return jsonb_build_object('role', p_role, 'permission', p_perm, 'state', p_state);
end
$$;

create function private.set_role_screen(p_role text, p_screen text, p_hidden boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.require_permissions_manager();
  if p_role = 'admin' or p_role not in ('academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor',
      'courses_supervisor', 'accountant', 'center_supervisor', 'teacher', 'student', 'guardian') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_role_not_editable'));
  end if;
  if not (p_screen = any (private.screen_codes())) then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_unknown_screen'));
  end if;
  if p_hidden then
    insert into public.role_hidden_screens (role, screen, updated_by) values (p_role, p_screen, (select auth.uid()))
    on conflict (role, screen) do nothing;
  else
    delete from public.role_hidden_screens where role = p_role and screen = p_screen;
  end if;
  return jsonb_build_object('role', p_role, 'screen', p_screen, 'hidden', p_hidden);
end
$$;

-- لا يُستثنى «مدير النظام» بسحب ولا إخفاء، ولا يعدّل المدير استثناءات نفسه
create function private.check_user_target(p_user uuid) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not exists (select 1 from public.profiles where id = p_user) then
    perform private.raise_error('not_found', jsonb_build_object('entity', 'profile'));
  end if;
  if p_user = (select auth.uid()) then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_target_self'));
  end if;
  if exists (select 1 from public.user_global_roles where user_id = p_user and role = 'admin') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_target_admin'));
  end if;
end
$$;

-- صلاحية مستخدم: 'default' | 'grant' (منحة فردية عامة) | 'deny' (سحب)
create function private.set_user_permission(p_user uuid, p_perm text, p_state text, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.require_permissions_manager();
  perform private.check_user_target(p_user);
  if not exists (select 1 from public.permissions where code = p_perm) then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_unknown_permission'));
  end if;
  if p_state not in ('default', 'grant', 'deny') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_bad_state'));
  end if;
  delete from public.user_permission_denials where user_id = p_user and permission = p_perm;
  update public.user_permission_grants set revoked_at = now()
   where user_id = p_user and permission = p_perm and center_id is null and revoked_at is null;
  if p_state = 'grant' then
    insert into public.user_permission_grants (user_id, permission, center_id, granted_by, reason)
    values (p_user, p_perm, null, (select auth.uid()),
            coalesce(nullif(trim(p_reason), ''), 'منحة من شاشة الصلاحيات (D160)'));
  elsif p_state = 'deny' then
    insert into public.user_permission_denials (user_id, permission, reason, created_by)
    values (p_user, p_perm, nullif(trim(p_reason), ''), (select auth.uid()));
  end if;
  return jsonb_build_object('user_id', p_user, 'permission', p_perm, 'state', p_state);
end
$$;

-- شاشة مستخدم: 'default' (كما في أدواره) | 'show' | 'hide'
create function private.set_user_screen(p_user uuid, p_screen text, p_state text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.require_permissions_manager();
  perform private.check_user_target(p_user);
  if not (p_screen = any (private.screen_codes())) then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_unknown_screen'));
  end if;
  if p_state = 'default' then
    delete from public.user_screen_overrides where user_id = p_user and screen = p_screen;
  elsif p_state in ('show', 'hide') then
    insert into public.user_screen_overrides (user_id, screen, hidden, updated_by)
    values (p_user, p_screen, p_state = 'hide', (select auth.uid()))
    on conflict (user_id, screen) do update set hidden = excluded.hidden, updated_by = excluded.updated_by, updated_at = now();
  else
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'perm_bad_state'));
  end if;
  return jsonb_build_object('user_id', p_user, 'screen', p_screen, 'state', p_state);
end
$$;

-- ملف صلاحيات مستخدم لشاشة الإدارة: أدواره، ومنحه وسحوبه الفردية، وشاشاته، وصلاحياته الفعلية
create function private.permissions_profile(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.require_permissions_manager();
  return (
    select jsonb_build_object(
      'id', p.id, 'full_name', p.full_name, 'account_kind', p.account_kind, 'active', p.active,
      'global_roles', coalesce((select jsonb_agg(ur.role order by ur.role) from public.user_global_roles ur where ur.user_id = p.id), '[]'::jsonb),
      'memberships', coalesce((select jsonb_agg(jsonb_build_object('role', m.role, 'center', c.name) order by c.name)
                               from public.center_memberships m join public.centers c on c.id = m.center_id
                               where m.user_id = p.id and m.active), '[]'::jsonb),
      'grants', coalesce((select jsonb_agg(jsonb_build_object('permission', g.permission, 'center_id', g.center_id, 'reason', g.reason, 'expires_at', g.expires_at))
                          from public.user_permission_grants g
                          where g.user_id = p.id and g.revoked_at is null and (g.expires_at is null or g.expires_at > now())), '[]'::jsonb),
      'denials', coalesce((select jsonb_agg(d.permission) from public.user_permission_denials d where d.user_id = p.id), '[]'::jsonb),
      'effective', private.effective_permissions_of(p.id)
    ) || private.screen_rules_of(p.id)
    from public.profiles p where p.id = p_user);
end
$$;

-- الواجهات العامة (invoker) تمرّر إلى الخاصة
create function public.set_role_permission(p_role text, p_perm text, p_state text, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_role_permission(p_role, p_perm, p_state, p_note) $$;
create function public.set_role_screen(p_role text, p_screen text, p_hidden boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_role_screen(p_role, p_screen, p_hidden) $$;
create function public.set_user_permission(p_user uuid, p_perm text, p_state text, p_reason text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_user_permission(p_user, p_perm, p_state, p_reason) $$;
create function public.set_user_screen(p_user uuid, p_screen text, p_state text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_user_screen(p_user, p_screen, p_state) $$;
create function public.permissions_profile(p_user uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.permissions_profile(p_user) $$;

revoke all on function
  private.set_role_permission(text, text, text, text), public.set_role_permission(text, text, text, text),
  private.set_role_screen(text, text, boolean), public.set_role_screen(text, text, boolean),
  private.set_user_permission(uuid, text, text, text), public.set_user_permission(uuid, text, text, text),
  private.set_user_screen(uuid, text, text), public.set_user_screen(uuid, text, text),
  private.permissions_profile(uuid), public.permissions_profile(uuid),
  private.effective_permissions_of(uuid), private.screen_rules_of(uuid),
  private.is_permissions_manager(), private.require_permissions_manager(), private.check_user_target(uuid)
from public, anon;
grant execute on function
  private.set_role_permission(text, text, text, text), public.set_role_permission(text, text, text, text),
  private.set_role_screen(text, text, boolean), public.set_role_screen(text, text, boolean),
  private.set_user_permission(uuid, text, text, text), public.set_user_permission(uuid, text, text, text),
  private.set_user_screen(uuid, text, text), public.set_user_screen(uuid, text, text),
  private.permissions_profile(uuid), public.permissions_profile(uuid),
  private.effective_permissions_of(uuid), private.screen_rules_of(uuid),
  private.is_permissions_manager(), private.require_permissions_manager(), private.check_user_target(uuid)
to authenticated;
revoke all on function private.screen_codes() from public, anon;
