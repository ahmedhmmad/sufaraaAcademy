-- D116 (2): مسمّيات الأدوار قابلة للتعديل (مثل «مدير قسم التحفيظ» بدل «مشرف التحفيظ»). الدور الداخلي وصلاحياته
-- لا تتغير؛ المسمّى للعرض في الواجهة والمطبوعات وسجلات الاعتماد. التعديل بصلاحية role_titles.manage (المدير، وتُمنح لغيره).
create table public.role_titles (
  role text primary key check (role in ('admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor',
                                        'accountant', 'center_supervisor', 'teacher', 'staff')),
  title text not null check (char_length(btrim(title)) between 2 and 60),
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.role_titles enable row level security;
alter table public.role_titles force row level security;
create policy role_titles_select on public.role_titles for select to authenticated using (private.current_user_active());
revoke all on public.role_titles from anon, authenticated;
grant select on public.role_titles to authenticated;
create trigger trg_audit after insert or update or delete on public.role_titles for each row execute function private.audit_row();

insert into public.role_titles (role, title) values
  ('admin', 'مدير النظام'), ('general_supervisor', 'المشرف العام'), ('secretary', 'السكرتير العام'),
  ('hifz_supervisor', 'مشرف التحفيظ'), ('courses_supervisor', 'مشرف الدورات'), ('accountant', 'المحاسب'),
  ('center_supervisor', 'مشرف مركز'), ('teacher', 'معلم'), ('staff', 'موظف');

create function private.role_title(p_role text) returns text
language sql stable security definer set search_path = ''
as $$ select coalesce((select title from public.role_titles where role = p_role), p_role) $$;
revoke all on function private.role_title(text) from public, anon;
grant execute on function private.role_title(text) to authenticated;

create function private.set_role_title(p_role text, p_title text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.has_permission('role_titles.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'role_titles.manage'));
  end if;
  if not exists (select 1 from public.role_titles where role = p_role) then perform private.raise_error('not_found'); end if;
  if p_title is null or char_length(btrim(p_title)) not between 2 and 60 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end if;
  update public.role_titles set title = btrim(p_title), updated_at = now(), updated_by = (select auth.uid()) where role = p_role;
  return jsonb_build_object('role', p_role, 'title', btrim(p_title));
end
$$;
create function public.set_role_title(p_role text, p_title text) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_role_title(p_role, p_title) $$;
revoke all on function private.set_role_title(text, text), public.set_role_title(text, text) from public, anon;
grant execute on function private.set_role_title(text, text), public.set_role_title(text, text) to authenticated;

-- «مشرف مركز» وظيفةً، و«مشرف المركز» للشخص (بطلب المالك): تُعرَّف الكلمة الأخيرة إن لم تكن معرَّفة
create function private.title_definite(p text) returns text
language sql immutable set search_path = ''
as $$
  select case when btrim(p) ~ ' ' and regexp_replace(btrim(p), '^.* ', '') !~ '^ال'
              then regexp_replace(btrim(p), ' ([^ ]+)$', ' ال\1') else p end
$$;
revoke all on function private.title_definite(text) from public, anon;
grant execute on function private.title_definite(text) to authenticated;

-- صفة المعتمِد في الطلبيات وغيرها (D88) من المسمّيات المعدّلة
create or replace function private.actor_title(p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (select private.role_title(r.role) from public.user_global_roles r where r.user_id = p_user
      order by case r.role when 'admin' then 1 when 'general_supervisor' then 2 when 'secretary' then 3 else 4 end limit 1),
    (select private.title_definite(private.role_title('center_supervisor')) from public.center_memberships m where m.user_id = p_user and m.active and m.role = 'center_supervisor' limit 1),
    'المعتمِد')
$$;

-- منح تعديل المسمّيات لغير المدير (بطلب المالك): منحة فردية role_titles.manage، يمنحها ويسحبها المدير (أو من يملك permissions.grant)
create function private.set_role_titles_delegate(p_user uuid, p_grant boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not (exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role = 'admin')
          or private.has_permission('permissions.grant', null)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'permissions.grant'));
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user and p.account_kind = 'staff') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'not_staff'));
  end if;
  if p_grant then
    if not exists (select 1 from public.user_permission_grants g where g.user_id = p_user and g.permission = 'role_titles.manage'
                    and g.revoked_at is null and (g.expires_at is null or g.expires_at > now())) then
      insert into public.user_permission_grants (user_id, permission, center_id, granted_by, reason)
      values (p_user, 'role_titles.manage', null, (select auth.uid()), 'تعديل مسمّيات الأدوار (D116)');
    end if;
  else
    update public.user_permission_grants set revoked_at = now()
     where user_id = p_user and permission = 'role_titles.manage' and revoked_at is null;
  end if;
  return jsonb_build_object('user_id', p_user, 'granted', p_grant);
end
$$;
create function public.set_role_titles_delegate(p_user uuid, p_grant boolean) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_role_titles_delegate(p_user, p_grant) $$;
revoke all on function private.set_role_titles_delegate(uuid, boolean), public.set_role_titles_delegate(uuid, boolean) from public, anon;
grant execute on function private.set_role_titles_delegate(uuid, boolean), public.set_role_titles_delegate(uuid, boolean) to authenticated;

-- من مُنح التعديل (لعرضهم في التبويب)
create function private.role_titles_delegates() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name), '[]')
  from public.user_permission_grants g join public.profiles p on p.id = g.user_id
  where g.permission = 'role_titles.manage' and g.revoked_at is null and (g.expires_at is null or g.expires_at > now())
    and private.has_permission('role_titles.manage', null)
$$;
create function public.role_titles_delegates() returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.role_titles_delegates() $$;
revoke all on function private.role_titles_delegates(), public.role_titles_delegates() from public, anon;
grant execute on function private.role_titles_delegates(), public.role_titles_delegates() to authenticated;
