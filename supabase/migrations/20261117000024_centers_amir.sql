-- D120: «أمير مراكز» (spec/40، بطلب المالك 2026-11-17). مجموعة مراكز باسمها (مثل «الدرداء») وأميرها؛ للأمير صلاحيات مشرف
-- المركز في كل مراكز مجموعته. التنفيذ: عضوية «مشرف مركز» مُعلَّمة بالمجموعة (amir_group_id) لكل مركز في المجموعة،
-- تُنشأ وتُنهى تلقائياً مع تغيّر المجموعة أو أميرها، فيعمل له كل ما يقوم على الصلاحية أو على دور المشرف، دون أن يحلّ
-- محل مشرف المركز الواحد (D101). اللقب: مسمّى الدور «أمير مراكز» (قابل للتعديل، D116) + اسم المجموعة.

-- ---------------------------------------------------------------- الجداول
create table public.center_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (char_length(btrim(name)) between 2 and 60),
  created_at timestamptz not null default now(),
  created_by uuid
);
create table public.center_group_members (
  center_id uuid primary key references public.centers (id),   -- المركز في مجموعة واحدة على الأكثر
  group_id uuid not null references public.center_groups (id) on delete cascade,
  added_at timestamptz not null default now()
);
create table public.center_group_amirs (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.center_groups (id) on delete cascade,
  user_id uuid not null references public.profiles (id),
  active boolean not null default true,
  valid_from date not null default current_date,
  valid_to date,
  created_at timestamptz not null default now(),
  created_by uuid
);
create unique index center_group_amirs_one_active on public.center_group_amirs (group_id) where active;
create index center_group_amirs_user_idx on public.center_group_amirs (user_id) where active;

do $$
declare t text;
begin
  foreach t in array array['center_groups', 'center_group_members', 'center_group_amirs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy %I on public.%I for select to authenticated using (private.current_user_active())', t || '_select', t);
    execute format('create trigger trg_audit after insert or update or delete on public.%I for each row execute function private.audit_row()', t);
  end loop;
end
$$;

-- ---------------------------------------------------------------- عضويات الأمير
alter table public.center_memberships add column amir_group_id uuid references public.center_groups (id);
-- مشرف واحد للمركز (D101): عضوية الأمير لا تُحسب منه
drop index public.center_memberships_one_supervisor;
create unique index center_memberships_one_supervisor
  on public.center_memberships (center_id) where role = 'center_supervisor' and active and amir_group_id is null;

-- مزامنة عضويات الأمراء مع المجموعات: لكل (أمير نشط، مركز في مجموعته) عضوية «مشرف مركز» معلَّمة، وما عداها يُنهى.
-- من هو مشرف المركز فعلاً لا تُضاف له عضوية ثانية (صلاحياته قائمة).
create function private.sync_amir_memberships() returns void
language plpgsql security definer set search_path = ''
as $$
begin
  update public.center_memberships m set active = false, valid_to = greatest(m.valid_from, current_date)
   where m.amir_group_id is not null and m.active
     and not exists (select 1 from public.center_group_amirs a join public.center_group_members g on g.group_id = a.group_id
                      where a.active and a.group_id = m.amir_group_id and a.user_id = m.user_id and g.center_id = m.center_id);
  insert into public.center_memberships (user_id, center_id, role, valid_from, amir_group_id)
  select a.user_id, g.center_id, 'center_supervisor', current_date, a.group_id
    from public.center_group_amirs a join public.center_group_members g on g.group_id = a.group_id
   where a.active
     and not exists (select 1 from public.center_memberships m
                      where m.user_id = a.user_id and m.center_id = g.center_id and m.role = 'center_supervisor' and m.active);
end
$$;
create function private.trg_sync_amirs() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin perform private.sync_amir_memberships(); return null; end $$;
create trigger trg_sync_amirs after insert or update or delete on public.center_group_members for each statement execute function private.trg_sync_amirs();
create trigger trg_sync_amirs after insert or update or delete on public.center_group_amirs for each statement execute function private.trg_sync_amirs();
revoke all on function private.sync_amir_memberships(), private.trg_sync_amirs() from public, anon, authenticated;

-- ---------------------------------------------------------------- اللقب
alter table public.role_titles drop constraint role_titles_role_check;
alter table public.role_titles add constraint role_titles_role_check check (role in ('admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor',
  'accountant', 'center_supervisor', 'teacher', 'staff', 'centers_amir'));
insert into public.role_titles (role, title) values ('centers_amir', 'أمير مراكز') on conflict (role) do nothing;

-- «أمير مراكز الدرداء»: المسمّى + اسم المجموعة
create function private.amir_title(p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select private.role_title('centers_amir') || ' ' || string_agg(g.name, ' و' order by g.name)
    from public.center_group_amirs a join public.center_groups g on g.id = a.group_id
   where a.user_id = p_user and a.active
  having count(*) > 0
$$;
revoke all on function private.amir_title(uuid) from public, anon;
grant execute on function private.amir_title(uuid) to authenticated;

-- صفة المعتمِد (D88): الأمير بلقبه قبل «مشرف المركز»
create or replace function private.actor_title(p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (select private.role_title(r.role) from public.user_global_roles r where r.user_id = p_user
      order by case r.role when 'admin' then 1 when 'general_supervisor' then 2 when 'secretary' then 3 else 4 end limit 1),
    private.amir_title(p_user),
    (select private.title_definite(private.role_title('center_supervisor')) from public.center_memberships m where m.user_id = p_user and m.active and m.role = 'center_supervisor' and m.amir_group_id is null limit 1),
    'المعتمِد')
$$;

-- ---------------------------------------------------------------- تعيين مشرف المركز: لا يمسّ عضوية الأمير
create or replace function private.appoint_center_supervisor(p_center uuid, p_user uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.centers;
  m public.center_memberships;
  v_today date;
  v_replaced uuid[];
begin
  select * into c from public.centers where id = p_center for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('centers.assign_supervisor', p_center);
  if not c.active then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
  end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then
    perform private.raise_error('not_found');
  end if;
  if not exists (select 1 from public.profiles where id = p_user and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'supervisor_must_be_active'));
  end if;
  v_today := private.center_today(p_center);

  select * into m from public.center_memberships
  where center_id = p_center and role = 'center_supervisor' and active and user_id = p_user and amir_group_id is null;
  if found then
    return jsonb_build_object('center_id', p_center, 'supervisor_id', p_user, 'replaced', '[]'::jsonb, 'changed', false);
  end if;

  with ended as (
    update public.center_memberships
    set active = false, valid_to = greatest(valid_from, v_today)
    where center_id = p_center and role = 'center_supervisor' and active and amir_group_id is null
    returning user_id)
  select coalesce(array_agg(user_id), '{}') into v_replaced from ended;

  -- الأمير يُعيَّن مشرفاً للمركز: تتحول عضويته المعلَّمة إلى عضوية مشرف عادية
  update public.center_memberships set amir_group_id = null
   where center_id = p_center and user_id = p_user and role = 'center_supervisor' and active and amir_group_id is not null
   returning * into m;
  if not found then
    insert into public.center_memberships (user_id, center_id, role, valid_from)
    values (p_user, p_center, 'center_supervisor', v_today) returning * into m;
  end if;
  return jsonb_build_object('center_id', p_center, 'supervisor_id', p_user, 'replaced', to_jsonb(v_replaced), 'changed', true);
end
$$;

-- ---------------------------------------------------------------- الإدارة: مجموعة ومراكزها وأميرها (centers.assign_supervisor عام)
create function private.save_center_group(p_id uuid, p_name text, p_centers uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare g public.center_groups;
begin
  if not private.has_permission('centers.assign_supervisor', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'centers.assign_supervisor'));
  end if;
  begin
    if p_id is null then
      insert into public.center_groups (name, created_by) values (btrim(p_name), (select auth.uid())) returning * into g;
    else
      update public.center_groups set name = btrim(p_name) where id = p_id returning * into g;
      if not found then perform private.raise_error('not_found'); end if;
    end if;
  exception
    when check_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name')));
    when unique_violation then perform private.raise_error('duplicate', jsonb_build_object('reason', 'group_name_taken'));
  end;
  if exists (select 1 from public.center_group_members m where m.center_id = any (coalesce(p_centers, '{}')) and m.group_id <> g.id) then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'center_in_other_group'));
  end if;
  delete from public.center_group_members where group_id = g.id and not (center_id = any (coalesce(p_centers, '{}')));
  insert into public.center_group_members (center_id, group_id)
  select c, g.id from unnest(coalesce(p_centers, '{}')) c
   where exists (select 1 from public.centers where id = c)
  on conflict (center_id) do nothing;
  return to_jsonb(g);
end
$$;

create function private.set_group_amir(p_group uuid, p_user uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.has_permission('centers.assign_supervisor', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'centers.assign_supervisor'));
  end if;
  if not exists (select 1 from public.center_groups where id = p_group) then perform private.raise_error('not_found'); end if;
  if p_user is not null and not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff' and active) then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'not_staff'));
  end if;
  if exists (select 1 from public.center_group_amirs where group_id = p_group and active and user_id is not distinct from p_user) then
    return jsonb_build_object('group_id', p_group, 'user_id', p_user, 'changed', false);
  end if;
  update public.center_group_amirs set active = false, valid_to = greatest(valid_from, current_date) where group_id = p_group and active;
  if p_user is not null then
    insert into public.center_group_amirs (group_id, user_id, created_by) values (p_group, p_user, (select auth.uid()));
  end if;
  return jsonb_build_object('group_id', p_group, 'user_id', p_user, 'changed', true);
end
$$;

create function private.delete_center_group(p_group uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.has_permission('centers.assign_supervisor', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'centers.assign_supervisor'));
  end if;
  update public.center_group_amirs set active = false, valid_to = greatest(valid_from, current_date) where group_id = p_group and active;
  delete from public.center_group_members where group_id = p_group;
  update public.center_memberships set amir_group_id = null where amir_group_id = p_group and not active;
  delete from public.center_group_amirs where group_id = p_group;
  delete from public.center_groups where id = p_group;
  return jsonb_build_object('id', p_group, 'deleted', true);
end
$$;

revoke all on function private.save_center_group(uuid, text, uuid[]), private.set_group_amir(uuid, uuid), private.delete_center_group(uuid) from public, anon;
grant execute on function private.save_center_group(uuid, text, uuid[]), private.set_group_amir(uuid, uuid), private.delete_center_group(uuid) to authenticated;
create function public.save_center_group(p_id uuid, p_name text, p_centers uuid[]) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.save_center_group(p_id, p_name, p_centers) $$;
create function public.set_group_amir(p_group uuid, p_user uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_group_amir(p_group, p_user) $$;
create function public.delete_center_group(p_group uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.delete_center_group(p_group) $$;
revoke all on function public.save_center_group(uuid, text, uuid[]), public.set_group_amir(uuid, uuid), public.delete_center_group(uuid) from public, anon;
grant execute on function public.save_center_group(uuid, text, uuid[]), public.set_group_amir(uuid, uuid), public.delete_center_group(uuid) to authenticated;
