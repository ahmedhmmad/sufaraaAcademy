-- 4A: قوالب التقييم بإصدارات (خطة المرحلة 4، 17-phase4-plan.md §3.1). القوالب على مستوى الأكاديمية (صلاحية الإدارة العامة).
-- الإصدار لا يتغير بعد إنشائه: التعديل يُنشئ إصداراً جديداً، والاختبارات تحتفظ بلقطة من القالب وقت إنشائها (BR-3.2).

-- هل المستخدم من الطاقم (دور عام أو عضوية مركز نشطة)؟ القوالب لا يراها طالب ولا ولي أمر.
create function private.is_staff() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (
    exists (select 1 from public.user_global_roles where user_id = (select auth.uid()))
    or exists (select 1 from public.center_memberships where user_id = (select auth.uid()) and active))
$$;
revoke all on function private.is_staff() from public, anon;
grant execute on function private.is_staff() to authenticated;

create table public.evaluation_templates (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  kind text not null check (kind in ('juz_test', 'monthly', 'recital', 'khatm', 'course_final', 'course_test')),
  version int not null check (version >= 1),
  criteria jsonb not null,
  grade_bands jsonb not null,
  active boolean not null default true,
  client_op_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  unique (name, version)
);
create unique index evaluation_templates_one_active on public.evaluation_templates (name) where active;
create unique index evaluation_templates_op on public.evaluation_templates (created_by, client_op_id) where client_op_id is not null;
create index evaluation_templates_updated_idx on public.evaluation_templates (updated_at);
create trigger trg_audit after insert or update or delete on public.evaluation_templates
  for each row execute function private.audit_row();

-- ---------------------------------------------------------------- التحقق من بنية القالب (يُستدعى من trigger ومن الاختبارات)
-- criteria: {"items":[{"key","label","weight","max"}], "penalties":{"mistake":n,"hesitation":n}, "pass_mark":n}
-- grade_bands: [{"min":n,"label":"..."}]
create function private.validate_evaluation_template(p_criteria jsonb, p_bands jsonb) returns void
language plpgsql immutable set search_path = ''
as $$
declare
  it jsonb;
  k text;
  v_keys text[] := '{}';
  v_sum numeric := 0;
  v_mins numeric[] := '{}';
  b jsonb;
begin
  if jsonb_typeof(p_criteria) <> 'object' or jsonb_typeof(p_criteria -> 'items') <> 'array'
     or jsonb_array_length(p_criteria -> 'items') not between 1 and 20 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.items'), 'reason', 'template_items_invalid'));
  end if;
  for k in select jsonb_object_keys(p_criteria) loop
    if k not in ('items', 'penalties', 'pass_mark') then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.' || k), 'reason', 'template_unknown_field'));
    end if;
  end loop;

  for it in select * from jsonb_array_elements(p_criteria -> 'items') loop
    if jsonb_typeof(it) <> 'object'
       or jsonb_typeof(it -> 'key') <> 'string' or (it ->> 'key') !~ '^[a-z][a-z0-9_]{0,30}$'
       or jsonb_typeof(it -> 'label') <> 'string' or char_length(btrim(it ->> 'label')) not between 1 and 60
       or jsonb_typeof(it -> 'weight') <> 'number' or (it ->> 'weight')::numeric < 0
       or jsonb_typeof(it -> 'max') <> 'number' or (it ->> 'max')::numeric <= 0 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.items'), 'reason', 'template_item_invalid'));
    end if;
    if (it ->> 'key') = any (v_keys) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.items'), 'reason', 'template_duplicate_key'));
    end if;
    v_keys := v_keys || (it ->> 'key');
    v_sum := v_sum + (it ->> 'weight')::numeric;
  end loop;
  if v_sum <> 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.items'), 'reason', 'template_weights_must_sum_100'));
  end if;

  if p_criteria ? 'penalties' then
    if jsonb_typeof(p_criteria -> 'penalties') <> 'object' then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.penalties'), 'reason', 'template_penalties_invalid'));
    end if;
    for k in select jsonb_object_keys(p_criteria -> 'penalties') loop
      if k not in ('mistake', 'hesitation')
         or jsonb_typeof(p_criteria -> 'penalties' -> k) <> 'number' or (p_criteria -> 'penalties' ->> k)::numeric < 0
         or (p_criteria -> 'penalties' ->> k)::numeric > 100 then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.penalties'), 'reason', 'template_penalties_invalid'));
      end if;
    end loop;
  end if;

  if jsonb_typeof(p_criteria -> 'pass_mark') <> 'number' or (p_criteria ->> 'pass_mark')::numeric not between 0 and 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('criteria.pass_mark'), 'reason', 'template_pass_mark_invalid'));
  end if;

  if jsonb_typeof(p_bands) <> 'array' or jsonb_array_length(p_bands) not between 1 and 10 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('grade_bands'), 'reason', 'template_bands_invalid'));
  end if;
  for b in select * from jsonb_array_elements(p_bands) loop
    if jsonb_typeof(b) <> 'object' or jsonb_typeof(b -> 'min') <> 'number' or (b ->> 'min')::numeric not between 0 and 100
       or jsonb_typeof(b -> 'label') <> 'string' or char_length(btrim(b ->> 'label')) not between 1 and 40 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('grade_bands'), 'reason', 'template_bands_invalid'));
    end if;
    if (b ->> 'min')::numeric = any (v_mins) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('grade_bands'), 'reason', 'template_bands_invalid'));
    end if;
    v_mins := v_mins || (b ->> 'min')::numeric;
  end loop;
  -- التقديرات تغطي من 0 فلا تبقى درجة بلا تقدير
  if not (0::numeric = any (v_mins)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('grade_bands'), 'reason', 'template_bands_must_start_at_zero'));
  end if;
end
$$;

create function private.evaluation_templates_guard() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform private.validate_evaluation_template(new.criteria, new.grade_bands);
    new.created_at := now();
    new.created_by := (select auth.uid());
  else
    -- الإصدار ثابت: لا يتغير إلا `active`
    if new.name <> old.name or new.kind <> old.kind or new.version <> old.version
       or new.criteria <> old.criteria or new.grade_bands <> old.grade_bands then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_version_is_immutable'));
    end if;
  end if;
  new.updated_at := now();
  new.updated_by := (select auth.uid());
  return new;
end
$$;
create trigger trg_evaluation_templates_guard before insert or update on public.evaluation_templates
  for each row execute function private.evaluation_templates_guard();

alter table public.evaluation_templates enable row level security;
alter table public.evaluation_templates force row level security;
create policy evaluation_templates_select on public.evaluation_templates for select to authenticated
  using (private.is_staff());
grant select on public.evaluation_templates to authenticated;

-- ---------------------------------------------------------------- RPC
-- إنشاء قالب جديد (الإصدار 1) أو إصدار جديد لاسم قائم (يُعطَّل السابق). الصلاحية حسب النوع: تحفيظ (h) أو دورات (c).
create function private.upsert_evaluation_template(p_name text, p_kind text, p_criteria jsonb, p_grade_bands jsonb, p_client_op_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  t public.evaluation_templates;
  v_version int;
  v_name text := btrim(p_name);
begin
  if p_kind is null or p_kind not in ('juz_test', 'monthly', 'recital', 'khatm', 'course_final', 'course_test') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  perform private.require_perm('evaluation_templates.manage', null, case when p_kind like 'course%' then 'course' else 'hifz' end);
  if p_client_op_id is not null then
    select * into t from public.evaluation_templates where created_by = v_actor and client_op_id = p_client_op_id;
    if found then return to_jsonb(t); end if;
  end if;
  if v_name is null or char_length(v_name) not between 2 and 120 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name')));
  end if;
  -- إصدار جديد: النوع ثابت لاسم القالب
  select max(version) into v_version from public.evaluation_templates where name = v_name;
  if v_version is not null and exists (select 1 from public.evaluation_templates where name = v_name and kind <> p_kind) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_kind_is_immutable'));
  end if;
  update public.evaluation_templates set active = false where name = v_name and active;
  insert into public.evaluation_templates (name, kind, version, criteria, grade_bands, client_op_id)
  values (v_name, p_kind, coalesce(v_version, 0) + 1, p_criteria, p_grade_bands, p_client_op_id)
  returning * into t;
  return to_jsonb(t);
end
$$;

-- تعطيل/تفعيل إصدار (لا حذف فعلي). تفعيل إصدار يعطّل غيره لنفس الاسم.
create function private.set_evaluation_template_active(p_id uuid, p_active boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare t public.evaluation_templates;
begin
  select * into t from public.evaluation_templates where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('evaluation_templates.manage', null, case when t.kind like 'course%' then 'course' else 'hifz' end);
  if p_active is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('active'))); end if;
  if p_active then
    update public.evaluation_templates set active = false where name = t.name and active and id <> t.id;
  end if;
  update public.evaluation_templates set active = p_active where id = t.id returning * into t;
  return to_jsonb(t);
end
$$;

create function public.upsert_evaluation_template(p_name text, p_kind text, p_criteria jsonb, p_grade_bands jsonb, p_client_op_id uuid default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.upsert_evaluation_template(p_name, p_kind, p_criteria, p_grade_bands, p_client_op_id) $$;
create function public.set_evaluation_template_active(p_id uuid, p_active boolean)
returns jsonb language sql security invoker set search_path = '' as $$ select private.set_evaluation_template_active(p_id, p_active) $$;

revoke all on function
  private.validate_evaluation_template(jsonb, jsonb), private.evaluation_templates_guard(),
  private.upsert_evaluation_template(text, text, jsonb, jsonb, uuid), private.set_evaluation_template_active(uuid, boolean),
  public.upsert_evaluation_template(text, text, jsonb, jsonb, uuid), public.set_evaluation_template_active(uuid, boolean)
  from public, anon, authenticated;
grant execute on function
  private.upsert_evaluation_template(text, text, jsonb, jsonb, uuid), private.set_evaluation_template_active(uuid, boolean),
  public.upsert_evaluation_template(text, text, jsonb, jsonb, uuid), public.set_evaluation_template_active(uuid, boolean)
  to authenticated;
