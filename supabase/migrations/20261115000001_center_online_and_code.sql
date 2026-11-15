-- مراكز أونلاين واقتراح رمز المركز (D100): `centers.is_online`، و`next_center_code` (أول رمز شاغر بإضافة رقم أكبر عند التكرار).
-- upsert_center يزيد معاملاً اختيارياً أخيراً `p_is_online` (متوافق مع عقد v1: الاستدعاء القديم بالأسماء يعمل كما هو).
-- الإسقاط ضروري: تعريفان بمعاملات مختلفة يجعلان PostgREST يرفض الاستدعاء بالأسماء (PGRST203).

alter table public.centers add column is_online boolean not null default false;

drop function public.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int);
drop function private.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int);

create function private.upsert_center(
  p_id uuid, p_name text, p_code text, p_country text, p_currency text, p_timezone text,
  p_address text, p_phone text, p_active boolean, p_settings jsonb, p_expected_version int,
  p_is_online boolean default null
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.centers;
  v_settings jsonb;
begin
  if p_timezone is not null and not exists (select 1 from pg_timezone_names where name = p_timezone) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('timezone')));
  end if;
  if p_settings is not null then
    perform private.validate_center_settings(p_settings);
  end if;

  if p_id is null then
    perform private.require_perm('centers.manage', null);
    if p_settings is not null then
      perform private.require_perm('center_settings.manage', null);
    end if;
    begin
      insert into public.centers (name, code, country_code, currency, timezone, address, phone, active, settings, is_online)
      values (btrim(p_name), upper(btrim(p_code)), upper(p_country), upper(p_currency),
              coalesce(p_timezone, 'UTC'), nullif(btrim(p_address), ''), nullif(btrim(p_phone), ''),
              coalesce(p_active, true), coalesce(p_settings, '{}'::jsonb), coalesce(p_is_online, false))
      returning * into c;
    exception
      when unique_violation then
        perform private.raise_error('conflict', jsonb_build_object('field', 'name_or_code'));
      when check_violation or not_null_violation then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'code', 'country', 'currency')));
    end;
    return to_jsonb(c);
  end if;

  select * into c from public.centers where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('centers.manage', p_id);
  perform private.check_version(p_expected_version, c.version);
  if p_settings is not null then
    perform private.require_perm('center_settings.manage', p_id);
    v_settings := c.settings || p_settings;
  end if;
  -- بلد المركز وعملته لا يتغيران إن وُجدت حركات مالية (يُفحص عند بناء المالية؛ هنا نمنع التغيير الصامت)
  if (p_country is not null and upper(p_country) <> c.country_code) or (p_currency is not null and upper(p_currency) <> c.currency) then
    if exists (select 1 from public.students s where s.home_center_id = c.id) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'country_currency_locked_after_first_student'));
    end if;
  end if;
  begin
    update public.centers set
      name = coalesce(btrim(p_name), name),
      code = coalesce(upper(btrim(p_code)), code),
      country_code = coalesce(upper(p_country), country_code),
      currency = coalesce(upper(p_currency), currency),
      timezone = coalesce(p_timezone, timezone),
      address = case when p_address is null then address else nullif(btrim(p_address), '') end,
      phone = case when p_phone is null then phone else nullif(btrim(p_phone), '') end,
      active = coalesce(p_active, active),
      settings = coalesce(v_settings, settings),
      is_online = coalesce(p_is_online, is_online)
    where id = p_id returning * into c;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('field', 'name_or_code'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'code', 'country', 'currency')));
  end;
  return to_jsonb(c);
end
$$;

create function public.upsert_center(
  p_id uuid default null, p_name text default null, p_code text default null, p_country text default null,
  p_currency text default null, p_timezone text default null, p_address text default null, p_phone text default null,
  p_active boolean default null, p_settings jsonb default null, p_expected_version int default null,
  p_is_online boolean default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.upsert_center(p_id, p_name, p_code, p_country, p_currency, p_timezone, p_address, p_phone, p_active, p_settings, p_expected_version, p_is_online) $$;

-- أول رمز شاغر انطلاقاً من أساس مقترح: الأساس نفسه، فإن وُجد فالأساس مع رقم أكبر (2، 3، ...). الرمز النهائي يعدّله المستخدم.
create function private.next_center_code(p_base text) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_base text;
  v_code text;
  n int := 1;
begin
  perform private.require_perm('centers.manage', null);
  v_base := regexp_replace(upper(coalesce(p_base, '')), '[^A-Z0-9_-]', '', 'g');
  v_base := btrim(v_base, '-_');
  if char_length(v_base) < 2 then v_base := 'CENTER'; end if;
  v_base := left(v_base, 13);
  v_code := v_base;
  while exists (select 1 from public.centers where code = v_code) loop
    n := n + 1;
    v_code := v_base || n::text;
  end loop;
  return v_code;
end
$$;

create function public.next_center_code(p_base text)
returns text language sql security invoker set search_path = '' as $$ select private.next_center_code(p_base) $$;

revoke all on function
  private.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int, boolean),
  public.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int, boolean),
  private.next_center_code(text), public.next_center_code(text)
  from public, anon, authenticated;
grant execute on function
  private.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int, boolean),
  public.upsert_center(uuid, text, text, text, text, text, text, text, boolean, jsonb, int, boolean),
  private.next_center_code(text), public.next_center_code(text)
  to authenticated;
