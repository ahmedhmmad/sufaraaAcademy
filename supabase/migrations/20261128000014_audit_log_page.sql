-- D197 (spec/84): صفحة «سجل التعديلات».
--   1) audit.audit_values: القيم قبل/بعد لكل سطر تدقيق، خارج سلسلة الهاش. للإضافة فقط، ولا يُعدَّل إلا بالحجب
--      (حذف الحساب D179) أو بالاحتفاظ؛ فالسلسلة تبقى تثبت من فعل ماذا ومتى وأي حقول، والقيم تفصيل مرافق قابل للإخفاء.
--   2) audit.log_as: الإدراج بمنفِّذ صريح وبالقيم؛ وaudit.log يبقى كما هو (بالمنفِّذ الحالي، بلا قيم).
--   3) private.audit_row يحفظ القيم: التعديل بالحقول المتغيرة فقط، والإضافة بالصف الجديد، والحذف بالصف المحذوف.
--      المحجوب دائماً: الهوية المشفرة والمفاتيح والتوكنات والهاش والبيانات الثنائية. والنص الطويل يُقتطع.
--   4) الدخول والخروج من سجل Supabase Auth نفسه (auth.audit_log_entries)، والدخول الفاشل من الخادم (log_login_failed).
--   5) القراءة: audit_log_page بصلاحية audit.read، بمرشحات ومؤشر، مع اسم المنفِّذ والمركز واسم الكيان.
--   6) شاشة «audit» في كتالوج الشاشات (D160).

-- ---------------------------------------------------------------- 1) القيم
create table audit.audit_values (
  audit_id bigint primary key,
  at timestamptz not null,
  old jsonb,
  new jsonb,
  redacted_at timestamptz
);
create index audit_values_at_idx on audit.audit_values (at);

create function audit.block_values_mutation() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_setting('audit.values_maintenance', true) = 'on' then
    return coalesce(new, old);
  end if;
  raise exception using errcode = 'P0001', message = 'forbidden',
    detail = '{"reason":"audit_values is append-only"}';
end
$$;
create trigger audit_values_immutable before update or delete on audit.audit_values
  for each row execute function audit.block_values_mutation();

-- حجب قيم كيان (حذف الحساب D179، أو طلب إخفاء): كل مفتاح يصير «محجوب»، ويبقى سطر التدقيق والسلسلة كما هما
create function audit.redact_entity_values(p_entity_type text, p_entity_id text) returns int
language plpgsql security definer
set search_path = ''
as $$
declare v_n int;
begin
  perform set_config('audit.values_maintenance', 'on', true);
  update audit.audit_values v set
    old = (select jsonb_object_agg(k, to_jsonb('محجوب'::text)) from jsonb_object_keys(v.old) k),
    new = (select jsonb_object_agg(k, to_jsonb('محجوب'::text)) from jsonb_object_keys(v.new) k),
    redacted_at = now()
  from audit.audit_log a
  where a.id = v.audit_id and a.entity_type = p_entity_type and a.entity_id = p_entity_id and v.redacted_at is null;
  get diagnostics v_n = row_count;
  perform set_config('audit.values_maintenance', 'off', true);
  return v_n;
end
$$;

-- الاحتفاظ: تُزال القيم مع أقسامها (7 سنوات، spec/08 §3)
create function audit.purge_values_before(p_before timestamptz) returns int
language plpgsql security definer
set search_path = ''
as $$
declare v_n int;
begin
  perform set_config('audit.values_maintenance', 'on', true);
  delete from audit.audit_values where at < p_before;
  get diagnostics v_n = row_count;
  perform set_config('audit.values_maintenance', 'off', true);
  return v_n;
end
$$;

-- تنقية القيم: حجب الأسرار والثنائيات، واقتطاع الطويل
create function audit.clean_values(p jsonb) returns jsonb
language sql immutable
set search_path = ''
as $$
  select case when p is null then null else coalesce((
    select jsonb_object_agg(k, case
      when k ~ '(_enc$|token|secret|password|_hash$|^hash$|^public_key$|^key_id$)' then to_jsonb('محجوب'::text)
      when jsonb_typeof(v) = 'string' and (v #>> '{}') ~ '^\\x[0-9a-f]{32,}$' then to_jsonb('محجوب'::text)
      when length(v::text) > 1000 then to_jsonb(left(case when jsonb_typeof(v) = 'string' then v #>> '{}' else v::text end, 1000) || '…')
      else v end)
    from jsonb_each(p) as e(k, v)), '{}'::jsonb) end
$$;

-- ---------------------------------------------------------------- 2) الإدراج بمنفِّذ صريح وبالقيم
create function audit.log_as(
  p_actor uuid, p_action text, p_entity_type text, p_entity_id text, p_center uuid,
  p_changed text[], p_meta jsonb, p_old jsonb, p_new jsonb
) returns bigint
language plpgsql security definer
set search_path = ''
as $$
declare
  v_head audit.chain_head;
  v_id bigint;
  v_at timestamptz := date_trunc('microseconds', clock_timestamp());
  v_meta jsonb := coalesce(p_meta, '{}'::jsonb);
  v_hash text;
begin
  select * into v_head from audit.chain_head where id for update;
  v_id := v_head.last_id + 1;
  v_hash := audit.row_digest(v_head.last_hash, v_id, v_at, p_actor, p_action, p_entity_type,
                             p_entity_id, p_center, p_changed, v_meta);
  insert into audit.audit_log (id, at, actor_id, action, entity_type, entity_id, center_id,
                               changed_fields, meta, prev_hash, row_hash)
  values (v_id, v_at, p_actor, p_action, p_entity_type, p_entity_id, p_center,
          p_changed, v_meta, v_head.last_hash, v_hash);
  update audit.chain_head set last_id = v_id, last_hash = v_hash where id;
  if p_old is not null or p_new is not null then
    insert into audit.audit_values (audit_id, at, old, new)
    values (v_id, v_at, audit.clean_values(p_old), audit.clean_values(p_new));
  end if;
  return v_id;
end
$$;

-- العقد القديم كما هو (نحو 20 حدثاً مسمّى يستدعونه)
create or replace function audit.log(
  p_action text, p_entity_type text, p_entity_id text, p_center uuid,
  p_changed text[] default null, p_meta jsonb default '{}'::jsonb
) returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  perform audit.log_as((select auth.uid()), p_action, p_entity_type, p_entity_id, p_center, p_changed, p_meta, null, null);
end
$$;

-- ---------------------------------------------------------------- 3) trigger الجداول بالقيم
create or replace function private.audit_row() returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  v_old jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_new jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_changed text[];
  v_center uuid;
  v_vold jsonb;
  v_vnew jsonb;
begin
  if tg_op = 'UPDATE' then
    select coalesce(array_agg(k order by k), '{}') into v_changed
    from jsonb_object_keys(v_new) as k
    where (v_old -> k) is distinct from (v_new -> k)
      and k not in ('version', 'updated_at', 'updated_by');
    if cardinality(v_changed) = 0 then
      return new;
    end if;
    select jsonb_object_agg(k, v_old -> k), jsonb_object_agg(k, v_new -> k)
      into v_vold, v_vnew from unnest(v_changed) as k;
  else
    select coalesce(array_agg(k order by k), '{}') into v_changed from jsonb_object_keys(v_row) as k;
    v_vold := v_old;
    v_vnew := v_new;
  end if;

  v_center := case
    when tg_table_name = 'centers' then (v_row ->> 'id')::uuid
    else nullif(v_row ->> 'center_id', '')::uuid
  end;

  perform audit.log_as(
    (select auth.uid()), lower(tg_op), tg_table_name,
    coalesce(v_row ->> 'id', concat_ws(':', v_row ->> 'user_id', v_row ->> 'role', v_row ->> 'permission')),
    v_center, v_changed, jsonb_build_object('table', tg_table_name), v_vold, v_vnew);
  return coalesce(new, old);
end
$$;

-- ---------------------------------------------------------------- 4) الدخول والخروج
-- من سجل Supabase Auth (يكتبه خادم المصادقة لكل دخول وخروج من الويب والتطبيق)؛ لا يُفشل الدخول أبداً.
create function private.audit_auth_event() returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  v_action text := new.payload ->> 'action';
  v_actor uuid;
  v_row jsonb := to_jsonb(new);
begin
  if v_action in ('login', 'logout') then
    begin
      v_actor := nullif(new.payload ->> 'actor_id', '')::uuid;
      perform audit.log_as(v_actor, 'auth_' || v_action, 'auth', v_actor::text, null, null,
        jsonb_strip_nulls(jsonb_build_object(
          'ip', nullif(v_row ->> 'ip_address', ''),
          'provider', new.payload -> 'traits' ->> 'provider',
          'username', new.payload ->> 'actor_username')),
        null, null);
    exception when others then
      null;
    end;
  end if;
  return new;
end
$$;
revoke all on function private.audit_auth_event() from public, anon, authenticated;

do $$
begin
  if to_regclass('auth.audit_log_entries') is not null then
    execute 'create trigger trg_sufraa_audit after insert on auth.audit_log_entries
             for each row execute function private.audit_auth_event()';
  end if;
end
$$;

-- الدخول الفاشل: الدخول يتم في المتصفح، فتبلّغ عنه نقطة الخادم /api/v1/auth/login-failed بمفتاح الخدمة (بحد معدل)
create function private.log_login_failed(p_identifier text, p_ip text, p_agent text, p_reason text)
returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  perform audit.log_as(null, 'auth_login_failed', 'auth', null, null, null,
    jsonb_strip_nulls(jsonb_build_object(
      'identifier', left(nullif(btrim(p_identifier), ''), 120),
      'ip', left(nullif(p_ip, ''), 64),
      'agent', left(nullif(p_agent, ''), 200),
      'reason', left(nullif(p_reason, ''), 40),
      'reported_by', 'browser')),
    null, null);
end
$$;
create function public.log_login_failed(p_identifier text, p_ip text, p_agent text, p_reason text) returns void
language sql security invoker set search_path = ''
as $$ select private.log_login_failed(p_identifier, p_ip, p_agent, p_reason) $$;
revoke all on function private.log_login_failed(text, text, text, text) from public, anon, authenticated;
revoke all on function public.log_login_failed(text, text, text, text) from public, anon, authenticated;
grant execute on function private.log_login_failed(text, text, text, text) to service_role;
grant execute on function public.log_login_failed(text, text, text, text) to service_role;

-- تصدير السجل نفسه يُسجَّل
create function private.audit_log_exported(p_filters jsonb) returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  if not private.has_permission('audit.read', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'audit.read'));
  end if;
  perform audit.log('audit_exported', 'audit_log', null, null, null, coalesce(p_filters, '{}'::jsonb));
end
$$;
create function public.audit_log_exported(p_filters jsonb) returns void
language sql security invoker set search_path = ''
as $$ select private.audit_log_exported(p_filters) $$;
revoke all on function private.audit_log_exported(jsonb) from public, anon;
revoke all on function public.audit_log_exported(jsonb) from public, anon;
grant execute on function private.audit_log_exported(jsonb) to authenticated;
grant execute on function public.audit_log_exported(jsonb) to authenticated;

-- ---------------------------------------------------------------- 5) القراءة
create index audit_log_at_idx on audit.audit_log (at desc, id desc);
create index audit_log_center_idx on audit.audit_log (center_id, at);

-- اسم الكيان من جدوله الحالي (المحذوف يرجع null)
create function private.audit_entity_name(p_type text, p_id text) returns text
language plpgsql stable security definer
set search_path = ''
as $$
declare v_id uuid;
begin
  if p_id is null or p_id !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return null;
  end if;
  v_id := p_id::uuid;
  return case p_type
    when 'profiles' then (select full_name from public.profiles where id = v_id)
    when 'auth' then (select full_name from public.profiles where id = v_id)
    when 'staff_details' then (select full_name from public.profiles where id = v_id)
    when 'students' then (select p.full_name from public.students s join public.profiles p on p.id = s.profile_id where s.id = v_id)
    when 'student_details' then (select p.full_name from public.students s join public.profiles p on p.id = s.profile_id where s.id = v_id)
    when 'centers' then (select name from public.centers where id = v_id)
    when 'circles' then (select name from public.circles where id = v_id)
    when 'programs' then (select name from public.programs where id = v_id)
    when 'exams' then (select title from public.exams where id = v_id)
    when 'enrollments' then (select p.full_name || ' — ' || c.name from public.enrollments e
                               join public.students s on s.id = e.student_id join public.profiles p on p.id = s.profile_id
                               join public.circles c on c.id = e.circle_id where e.id = v_id)
    else null
  end;
exception when others then
  return null;
end
$$;
revoke all on function private.audit_entity_name(text, text) from public, anon, authenticated;

create function private.audit_log_page(
  p_from timestamptz, p_to timestamptz, p_actor uuid, p_center uuid, p_entity_type text,
  p_action text, p_subject text, p_before_at timestamptz, p_before_id bigint, p_limit int
) returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare v_limit int := least(greatest(coalesce(p_limit, 50), 1), 1000);
begin
  if not private.has_permission('audit.read', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'audit.read'));
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(r) order by r.at desc, r.id desc)
    from (
      select a.id, a.at, a.actor_id, ap.full_name as actor_name, ap.username as actor_username,
             a.action, a.entity_type, a.entity_id, a.center_id, c.name as center_name,
             a.changed_fields, a.meta, v.old, v.new, v.redacted_at,
             private.audit_entity_name(a.entity_type, a.entity_id) as entity_name
      from audit.audit_log a
      left join audit.audit_values v on v.audit_id = a.id
      left join public.profiles ap on ap.id = a.actor_id
      left join public.centers c on c.id = a.center_id
      where (p_from is null or a.at >= p_from)
        and (p_to is null or a.at < p_to)
        and (p_actor is null or a.actor_id = p_actor)
        and (p_center is null or a.center_id = p_center)
        and (p_entity_type is null or a.entity_type = p_entity_type)
        and (p_action is null
             or (p_action = 'auth' and a.entity_type = 'auth')
             or (p_action in ('insert', 'update', 'delete') and a.action = p_action)
             or (p_action = 'event' and a.action not in ('insert', 'update', 'delete') and a.entity_type <> 'auth'))
        and (p_subject is null or a.entity_id = p_subject
             or v.old ->> 'student_id' = p_subject or v.new ->> 'student_id' = p_subject
             or v.old ->> 'user_id' = p_subject or v.new ->> 'user_id' = p_subject
             or v.old ->> 'teacher_id' = p_subject or v.new ->> 'teacher_id' = p_subject
             or v.old ->> 'profile_id' = p_subject or v.new ->> 'profile_id' = p_subject
             or v.old ->> 'circle_id' = p_subject or v.new ->> 'circle_id' = p_subject)
        and (p_before_at is null or (a.at, a.id) < (p_before_at, p_before_id))
      order by a.at desc, a.id desc
      limit v_limit
    ) r), '[]'::jsonb);
end
$$;

create function public.audit_log_page(
  p_from timestamptz default null, p_to timestamptz default null, p_actor uuid default null,
  p_center uuid default null, p_entity_type text default null, p_action text default null,
  p_subject text default null, p_before_at timestamptz default null, p_before_id bigint default null,
  p_limit int default 50
) returns jsonb
language sql stable security invoker
set search_path = ''
as $$
  select private.audit_log_page(p_from, p_to, p_actor, p_center, p_entity_type, p_action, p_subject,
                                p_before_at, p_before_id, p_limit)
$$;

-- المنفِّذون الذين لهم قيود (لقائمة المرشح)
create function private.audit_log_actors() returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not private.has_permission('audit.read', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'audit.read'));
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name)
    from public.profiles p
    where p.account_kind = 'staff' and exists (select 1 from audit.audit_log a where a.actor_id = p.id)), '[]'::jsonb);
end
$$;

create function public.audit_log_actors() returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.audit_log_actors() $$;

-- ---------------------------------------------------------------- الامتيازات
revoke all on all tables in schema audit from public, anon, authenticated;
revoke all on function audit.block_values_mutation() from public, anon, authenticated;
revoke all on function audit.log_as(uuid, text, text, text, uuid, text[], jsonb, jsonb, jsonb) from public, anon, authenticated;
revoke all on function audit.redact_entity_values(text, text) from public, anon, authenticated;
revoke all on function audit.purge_values_before(timestamptz) from public, anon, authenticated;
revoke all on function audit.clean_values(jsonb) from public, anon, authenticated;
grant execute on function audit.purge_values_before(timestamptz) to retention_job;
revoke all on function private.audit_log_page(timestamptz, timestamptz, uuid, uuid, text, text, text, timestamptz, bigint, int) from public, anon;
revoke all on function public.audit_log_page(timestamptz, timestamptz, uuid, uuid, text, text, text, timestamptz, bigint, int) from public, anon;
revoke all on function private.audit_log_actors() from public, anon;
revoke all on function public.audit_log_actors() from public, anon;
grant execute on function private.audit_log_actors() to authenticated;
grant execute on function private.audit_log_page(timestamptz, timestamptz, uuid, uuid, text, text, text, timestamptz, bigint, int) to authenticated;
grant execute on function public.audit_log_page(timestamptz, timestamptz, uuid, uuid, text, text, text, timestamptz, bigint, int) to authenticated;
grant execute on function public.audit_log_actors() to authenticated;

-- ---------------------------------------------------------------- 6) شاشة «سجل التعديلات» (D160، يطابق lib/screens.ts)
create or replace function private.screen_codes() returns text[]
language sql immutable set search_path = ''
as $$ select array['centers', 'students', 'staff', 'exams', 'certificates', 'reports', 'requests', 'finance',
                   'correspondence', 'archive', 'import', 'sync', 'settings', 'audit'] $$;
