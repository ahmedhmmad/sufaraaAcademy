-- 06: سجل التدقيق: للإضافة فقط، مقسَّم شهرياً، بسلسلة هاش (spec/08 §4، الخطة 4.12)
-- لا يُخزَّن فيه أي قيمة حقل، بل أسماء الحقول المتغيرة فقط، فلا يحتاج تعديلاً عند الإخفاء.

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'retention_job') then
    create role retention_job nologin;
  end if;
end
$$;
grant usage on schema audit to retention_job;

create table audit.chain_head (
  id boolean primary key default true check (id),
  last_id bigint not null default 0,
  last_hash text not null default repeat('0', 64)
);
insert into audit.chain_head default values;

create table audit.audit_log (
  id bigint not null,
  at timestamptz not null,
  actor_id uuid,
  action text not null,
  entity_type text not null,
  entity_id text,
  center_id uuid,
  changed_fields text[],
  meta jsonb not null default '{}'::jsonb,
  prev_hash text not null,
  row_hash text not null,
  primary key (id, at)
) partition by range (at);
create index audit_log_entity_idx on audit.audit_log (entity_type, entity_id);
create index audit_log_actor_idx on audit.audit_log (actor_id, at);

create table audit.audit_log_default partition of audit.audit_log default;

create table audit.audit_partition_seals (
  partition_name text primary key,
  period_start date not null,
  last_hash text not null,
  row_count bigint not null,
  sealed_at timestamptz not null default now()
);

create table audit.audit_retention_log (
  id bigint generated always as identity primary key,
  partition_name text not null,
  period_start date not null,
  seal_hash text not null,
  action text not null check (action in ('archived', 'dropped')),
  archive_uri text,
  at timestamptz not null default now()
);

-- إنشاء قسم الشهر عند الحاجة
create function audit.ensure_partition(p_month date) returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_start date := date_trunc('month', p_month)::date;
  v_name text := 'audit_log_' || to_char(v_start, 'YYYY_MM');
begin
  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'audit' and c.relname = v_name
  ) then
    execute format(
      'create table audit.%I partition of audit.audit_log for values from (%L) to (%L)',
      v_name, v_start, (v_start + interval '1 month')::date);
  end if;
end
$$;

select audit.ensure_partition((date '2026-10-01' + (n || ' month')::interval)::date)
from generate_series(0, 14) as n;

-- صيغة الهاش الموحدة (الإدراج والتحقق يستخدمانها معاً)
create function audit.row_digest(
  p_prev text, p_id bigint, p_at timestamptz, p_actor uuid, p_action text, p_entity_type text,
  p_entity_id text, p_center uuid, p_changed text[], p_meta jsonb
) returns text
language sql immutable
set search_path = ''
as $$
  select encode(extensions.digest(
    concat_ws('|',
      p_prev, p_id::text,
      to_char(p_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US'),
      coalesce(p_actor::text, ''), p_action, p_entity_type, coalesce(p_entity_id, ''),
      coalesce(p_center::text, ''), coalesce(array_to_string(p_changed, ','), ''), p_meta::text),
    'sha256'), 'hex')
$$;

-- الإدراج: يُسلسل بقفل صف رأس السلسلة، فيكون الترتيب والهاش متسقين
create function audit.log(
  p_action text, p_entity_type text, p_entity_id text, p_center uuid,
  p_changed text[] default null, p_meta jsonb default '{}'::jsonb
) returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_head audit.chain_head;
  v_id bigint;
  v_at timestamptz := clock_timestamp();
  v_hash text;
  v_actor uuid := (select auth.uid());
begin
  select * into v_head from audit.chain_head where id for update;
  v_id := v_head.last_id + 1;
  v_at := date_trunc('microseconds', v_at);
  v_hash := audit.row_digest(v_head.last_hash, v_id, v_at, v_actor, p_action, p_entity_type,
                             p_entity_id, p_center, p_changed, p_meta);
  insert into audit.audit_log (id, at, actor_id, action, entity_type, entity_id, center_id,
                               changed_fields, meta, prev_hash, row_hash)
  values (v_id, v_at, v_actor, p_action, p_entity_type, p_entity_id, p_center,
          p_changed, p_meta, v_head.last_hash, v_hash);
  update audit.chain_head set last_id = v_id, last_hash = v_hash where id;
end
$$;

-- منع التعديل والحذف مطلقاً. إزالة الأقسام المنتهية تتم بـ DROP PARTITION (DDL) من retention_job.
create function audit.block_mutation() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception using errcode = 'P0001', message = 'forbidden',
    detail = '{"reason":"audit_log is append-only"}';
end
$$;
create trigger audit_log_immutable before update or delete on audit.audit_log
  for each row execute function audit.block_mutation();

-- فحص السلسلة: يرجع أول id معطوب أو NULL. بعد إزالة أقسام قديمة (يوجد سجل احتفاظ)
-- يُقبل prev_hash الأول كمرساة.
create function audit.verify_chain() returns bigint
language plpgsql security definer
set search_path = ''
as $$
declare
  r audit.audit_log;
  v_prev text;
  v_first boolean := true;
  v_pruned boolean := exists (select 1 from audit.audit_retention_log);
begin
  for r in select * from audit.audit_log order by id loop
    if v_first then
      if not v_pruned and r.prev_hash <> repeat('0', 64) then
        return r.id;
      end if;
      v_first := false;
    elsif r.prev_hash <> v_prev then
      return r.id;
    end if;
    if r.row_hash <> audit.row_digest(r.prev_hash, r.id, r.at, r.actor_id, r.action, r.entity_type,
                                      r.entity_id, r.center_id, r.changed_fields, r.meta) then
      return r.id;
    end if;
    v_prev := r.row_hash;
  end loop;
  return null;
end
$$;

-- trigger عام للجداول الحساسة: أسماء الحقول المتغيرة فقط
create function private.audit_row() returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  v_old jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_new jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_changed text[];
  v_center uuid;
begin
  if tg_op = 'UPDATE' then
    select coalesce(array_agg(k order by k), '{}') into v_changed
    from jsonb_object_keys(v_new) as k
    where (v_old -> k) is distinct from (v_new -> k)
      and k not in ('version', 'updated_at', 'updated_by');
    if cardinality(v_changed) = 0 then
      return new;
    end if;
  else
    select coalesce(array_agg(k order by k), '{}') into v_changed from jsonb_object_keys(v_row) as k;
  end if;

  v_center := case
    when tg_table_name = 'centers' then (v_row ->> 'id')::uuid
    else nullif(v_row ->> 'center_id', '')::uuid
  end;

  perform audit.log(
    lower(tg_op), tg_table_name,
    coalesce(v_row ->> 'id', concat_ws(':', v_row ->> 'user_id', v_row ->> 'role', v_row ->> 'permission')),
    v_center, v_changed, jsonb_build_object('table', tg_table_name));
  return coalesce(new, old);
end
$$;

create trigger trg_audit after insert or update or delete on public.centers
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.profiles
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.user_global_roles
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.center_memberships
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.user_permission_grants
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.role_permissions
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.devices
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.consents
  for each row execute function private.audit_row();

-- قراءة السجل: RPC بصلاحية audit.read
create function private.audit_search(
  p_from timestamptz, p_to timestamptz, p_actor uuid, p_entity_type text, p_limit int
) returns setof audit.audit_log
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not private.has_permission('audit.read', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'audit.read'));
  end if;
  return query
    select * from audit.audit_log a
    where (p_from is null or a.at >= p_from)
      and (p_to is null or a.at < p_to)
      and (p_actor is null or a.actor_id = p_actor)
      and (p_entity_type is null or a.entity_type = p_entity_type)
    order by a.id desc
    limit least(coalesce(p_limit, 100), 500);
end
$$;

create function public.audit_search(
  p_from timestamptz default null, p_to timestamptz default null, p_actor uuid default null,
  p_entity_type text default null, p_limit int default 100
) returns setof audit.audit_log
language sql stable security invoker
set search_path = ''
as $$
  select * from private.audit_search(p_from, p_to, p_actor, p_entity_type, p_limit)
$$;

-- الامتيازات
revoke all on all tables in schema audit from public, anon, authenticated;
revoke all on all functions in schema audit from public, anon, authenticated;
revoke all on function private.audit_row() from public, anon, authenticated;
revoke all on function private.audit_search(timestamptz, timestamptz, uuid, text, int) from public, anon;
revoke all on function public.audit_search(timestamptz, timestamptz, uuid, text, int) from public, anon;
grant execute on function private.audit_search(timestamptz, timestamptz, uuid, text, int) to authenticated;
grant execute on function public.audit_search(timestamptz, timestamptz, uuid, text, int) to authenticated;
grant usage on schema audit to authenticated;  -- مطلوب لنوع الإرجاع audit.audit_log؛ لا امتياز على أي جدول
