-- 05: RLS والامتيازات لجداول الهوية (spec/04 §3)
-- لا كتابة مباشرة من authenticated على أي جدول هنا: الكتابة عبر RPC و Admin API فقط.

alter table public.centers enable row level security;
alter table public.profiles enable row level security;
alter table public.user_global_roles enable row level security;
alter table public.center_memberships enable row level security;
alter table public.permissions enable row level security;
alter table public.role_permissions enable row level security;
alter table public.user_permission_grants enable row level security;
alter table public.devices enable row level security;
alter table public.consents enable row level security;

alter table public.centers force row level security;
alter table public.profiles force row level security;
alter table public.user_global_roles force row level security;
alter table public.center_memberships force row level security;
alter table public.permissions force row level security;
alter table public.role_permissions force row level security;
alter table public.user_permission_grants force row level security;
alter table public.devices force row level security;
alter table public.consents force row level security;

create policy centers_select on public.centers for select to authenticated
  using (private.has_permission('centers.read', id));

create policy profiles_select on public.profiles for select to authenticated
  using (
    private.current_user_active()
    and (
      id = (select auth.uid())
      or private.has_permission('staff.read', null)
      or private.shares_center_with(id, 'staff.read')
    )
  );

create policy user_global_roles_select on public.user_global_roles for select to authenticated
  using (private.current_user_active()
         and (user_id = (select auth.uid()) or private.has_permission('staff.read', null)));

create policy center_memberships_select on public.center_memberships for select to authenticated
  using (private.current_user_active()
         and (user_id = (select auth.uid()) or private.has_permission('staff.read', center_id)));

create policy permissions_select on public.permissions for select to authenticated
  using (private.current_user_active());

create policy role_permissions_select on public.role_permissions for select to authenticated
  using (private.current_user_active());

create policy user_permission_grants_select on public.user_permission_grants for select to authenticated
  using (private.current_user_active()
         and (user_id = (select auth.uid()) or private.has_permission('permissions.grant', null)));

create policy devices_select on public.devices for select to authenticated
  using (
    private.current_user_active()
    and (
      user_id = (select auth.uid())
      or private.has_permission('devices.revoke', null)
      or private.shares_center_with(user_id, 'devices.revoke')
    )
  );

create policy consents_select on public.consents for select to authenticated
  using (
    private.current_user_active()
    and (
      subject_id = (select auth.uid())
      or given_by = (select auth.uid())
      or private.has_permission('consents.record', null)
      or private.shares_center_with(subject_id, 'consents.record')
    )
  );

-- الامتيازات: قراءة فقط. العمود national_id_enc محجوب؛ يُقرأ عبر RPC get_pii (المرحلة 2).
grant select on public.centers, public.user_global_roles, public.center_memberships,
  public.permissions, public.role_permissions, public.user_permission_grants,
  public.devices, public.consents to authenticated;
grant select (id, full_name, account_kind, username, phone, email, gender, birth_date, national_id_last4, photo_path,
  active, must_change_password, archived_at, pseudonymized_at, created_at, created_by, updated_at,
  updated_by, version) on public.profiles to authenticated;

-- service_role يتجاوز RLS، لكن يحتاج امتياز الجدول لعمليات Admin API
grant all on all tables in schema public to service_role;
