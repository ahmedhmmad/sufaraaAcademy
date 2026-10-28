-- كتالوج البرامج (D65): تُنشأ حلقات التحفيظ والدورات **عامةً** على مستوى الأكاديمية (برامج)، وتسمح الإدارة لكل مركز
-- بتنفيذ برامج معينة؛ ثم يفتح المركز (أو الإدارة) حلقة/دورة فعلية من البرنامج. الحلقات القائمة لا تتأثر (program_id اختياري).

create table public.programs (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (char_length(btrim(name)) between 2 and 120),
  type text not null check (type in ('hifz', 'course')),
  description text check (char_length(description) <= 1000),
  curriculum text check (char_length(curriculum) <= 300),
  delivery_mode text not null default 'in_person' check (delivery_mode in ('in_person', 'online', 'hybrid')),
  age_group text check (char_length(age_group) <= 200),
  gender text not null default 'mixed' check (gender in ('m', 'f', 'mixed')),
  capacity int check (capacity is null or (capacity >= 1 and capacity <= 500)),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1
);
create trigger trg_stamp before insert or update on public.programs for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.programs for each row execute function private.audit_row();

create table public.center_programs (
  center_id uuid not null references public.centers (id),
  program_id uuid not null references public.programs (id),
  allowed_by uuid,
  created_at timestamptz not null default now(),
  primary key (center_id, program_id)
);
create trigger trg_audit after insert or update or delete on public.center_programs for each row execute function private.audit_row();

alter table public.circles add column program_id uuid references public.programs (id);
create index circles_program_idx on public.circles (program_id);

-- القراءة: لأي طاقم نشط (يرى الكتالوج والمسموح)؛ الكتابة عبر الدوال فقط
create function private.is_staff_user() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (
    exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()))
    or exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active))
$$;
revoke all on function private.is_staff_user() from public, anon;
grant execute on function private.is_staff_user() to authenticated;

alter table public.programs enable row level security;
alter table public.programs force row level security;
alter table public.center_programs enable row level security;
alter table public.center_programs force row level security;
create policy programs_select on public.programs for select to authenticated using (private.is_staff_user());
create policy center_programs_select on public.center_programs for select to authenticated using (private.is_staff_user());
revoke all on public.programs, public.center_programs from anon, authenticated;
grant select on public.programs, public.center_programs to authenticated;

-- إنشاء/تعديل برنامج: للأدوار العامة التي تملك circles.manage على نوعه
create function private.upsert_program(
  p_id uuid, p_name text, p_type text, p_description text, p_curriculum text, p_delivery_mode text,
  p_age_group text, p_gender text, p_capacity int, p_active boolean, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare g public.programs;
begin
  if p_type is null or p_type not in ('hifz', 'course') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('type')));
  end if;
  if not private.has_permission('circles.manage', null, p_type) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  begin
    if p_id is null then
      insert into public.programs (name, type, description, curriculum, delivery_mode, age_group, gender, capacity, active)
      values (btrim(p_name), p_type, nullif(btrim(p_description), ''), nullif(btrim(p_curriculum), ''), coalesce(p_delivery_mode, 'in_person'),
              nullif(btrim(p_age_group), ''), coalesce(p_gender, 'mixed'), p_capacity, coalesce(p_active, true))
      returning * into g;
    else
      select * into g from public.programs where id = p_id for update;
      if not found then perform private.raise_error('not_found'); end if;
      if g.type <> p_type and not private.has_permission('circles.manage', null, g.type) then
        perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
      end if;
      perform private.check_version(p_expected_version, g.version);
      update public.programs set name = btrim(p_name), type = p_type, description = nullif(btrim(p_description), ''),
        curriculum = nullif(btrim(p_curriculum), ''), delivery_mode = coalesce(p_delivery_mode, delivery_mode),
        age_group = nullif(btrim(p_age_group), ''), gender = coalesce(p_gender, gender), capacity = p_capacity,
        active = coalesce(p_active, active)
      where id = p_id returning * into g;
    end if;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
    when check_violation or not_null_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'delivery_mode', 'gender', 'capacity')));
  end;
  return to_jsonb(g);
end
$$;

-- السماح لمركز بتنفيذ برنامج (أو سحب السماح): للأدوار العامة
create function private.set_center_program(p_center uuid, p_program uuid, p_allowed boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare g public.programs;
begin
  select * into g from public.programs where id = p_program;
  if not found or not exists (select 1 from public.centers where id = p_center) then perform private.raise_error('not_found'); end if;
  if not private.has_permission('circles.manage', null, g.type) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  if p_allowed then
    insert into public.center_programs (center_id, program_id, allowed_by) values (p_center, p_program, (select auth.uid())) on conflict do nothing;
  else
    delete from public.center_programs where center_id = p_center and program_id = p_program;
  end if;
  return jsonb_build_object('center_id', p_center, 'program_id', p_program, 'allowed', coalesce(p_allowed, false));
end
$$;

-- فتح حلقة/دورة فعلية من برنامج في مركز: للإدارة العامة في أي مركز، ولمشرف المركز في البرامج المسموحة لمركزه فقط
create function private.create_circle_from_program(p_center uuid, p_program uuid, p_name text, p_capacity int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare g public.programs; c public.circles;
begin
  select * into g from public.programs where id = p_program;
  if not found then perform private.raise_error('not_found'); end if;
  if not g.active then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_inactive')); end if;
  if not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
  if not private.has_permission('circles.manage', null, g.type) then
    perform private.require_perm('circles.manage', p_center, g.type);
    if not exists (select 1 from public.center_programs cp where cp.center_id = p_center and cp.program_id = p_program) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'program_not_allowed_for_center'));
    end if;
  end if;
  begin
    insert into public.circles (center_id, name, type, gender, capacity, delivery_mode, age_group, curriculum, program_id)
    values (p_center, btrim(coalesce(nullif(btrim(p_name), ''), g.name)), g.type, g.gender, coalesce(p_capacity, g.capacity),
            g.delivery_mode, g.age_group, g.curriculum, g.id)
    returning * into c;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
    when check_violation or not_null_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'capacity')));
  end;
  return to_jsonb(c);
end
$$;

revoke all on function private.upsert_program(uuid, text, text, text, text, text, text, text, int, boolean, int),
  private.set_center_program(uuid, uuid, boolean), private.create_circle_from_program(uuid, uuid, text, int) from public, anon;
grant execute on function private.upsert_program(uuid, text, text, text, text, text, text, text, int, boolean, int),
  private.set_center_program(uuid, uuid, boolean), private.create_circle_from_program(uuid, uuid, text, int) to authenticated;

create function public.upsert_program(
  p_id uuid default null, p_name text default null, p_type text default null, p_description text default null, p_curriculum text default null,
  p_delivery_mode text default null, p_age_group text default null, p_gender text default null, p_capacity int default null,
  p_active boolean default null, p_expected_version int default null
) returns jsonb language sql volatile security invoker set search_path = ''
as $$ select private.upsert_program(p_id, p_name, p_type, p_description, p_curriculum, p_delivery_mode, p_age_group, p_gender, p_capacity, p_active, p_expected_version) $$;
create function public.set_center_program(p_center uuid, p_program uuid, p_allowed boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_center_program(p_center, p_program, p_allowed) $$;
create function public.create_circle_from_program(p_center uuid, p_program uuid, p_name text default null, p_capacity int default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.create_circle_from_program(p_center, p_program, p_name, p_capacity) $$;
revoke all on function public.upsert_program(uuid, text, text, text, text, text, text, text, int, boolean, int),
  public.set_center_program(uuid, uuid, boolean), public.create_circle_from_program(uuid, uuid, text, int) from public, anon;
grant execute on function public.upsert_program(uuid, text, text, text, text, text, text, text, int, boolean, int),
  public.set_center_program(uuid, uuid, boolean), public.create_circle_from_program(uuid, uuid, text, int) to authenticated;

create or replace function private.upsert_circle(
  p_id uuid, p_center uuid, p_name text, p_type text, p_gender text, p_level text,
  p_schedule jsonb, p_capacity int, p_active boolean, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  if p_id is null then
    if p_type not in ('hifz', 'course') or p_center is null then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('center', 'type')));
    end if;
    if not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
    -- الإنشاء الحر (بلا برنامج) للأدوار العامة فقط؛ مشرف المركز ينشئ من البرامج المسموحة لمركزه (create_circle_from_program)
    if not private.has_permission('circles.manage', null, p_type) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage', 'reason', 'circle_requires_program'));
    end if;
    begin
      insert into public.circles (center_id, name, type, gender, level, schedule, capacity, active)
      values (p_center, btrim(p_name), p_type, coalesce(p_gender, 'mixed'), nullif(btrim(p_level), ''),
              coalesce(p_schedule, '{}'::jsonb), p_capacity, coalesce(p_active, true))
      returning * into c;
    exception
      when unique_violation then
        perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
      when check_violation or not_null_violation then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'gender', 'capacity')));
    end;
    return to_jsonb(c);
  end if;

  select * into c from public.circles where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  perform private.check_version(p_expected_version, c.version);
  if (p_center is not null and p_center <> c.center_id) or (p_type is not null and p_type <> c.type) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_center_and_type_are_immutable'));
  end if;
  -- إيقاف الحلقة يتطلب إنهاء تسجيلاتها أولاً (لا يضيع طالب بصمت)
  if p_active is false and c.active and exists (select 1 from public.enrollments e where e.circle_id = c.id and e.status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_active_enrollments'));
  end if;
  -- خفض السعة تحت عدد المسجلين مرفوض
  if p_capacity is not null and p_capacity < (select count(*) from public.enrollments e where e.circle_id = c.id and e.status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'capacity_below_active_enrollments'));
  end if;
  begin
    update public.circles set
      name = coalesce(btrim(p_name), name),
      gender = coalesce(p_gender, gender),
      level = case when p_level is null then level else nullif(btrim(p_level), '') end,
      schedule = coalesce(p_schedule, schedule),
      capacity = coalesce(p_capacity, capacity),
      active = coalesce(p_active, active),
      archived_at = case when p_active is false and active then now() when p_active is true then null else archived_at end
    where id = p_id returning * into c;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'gender', 'capacity')));
  end;
  return to_jsonb(c);
end
$$;
