-- D230 (spec/93، بقرار المالك 2026-11-30؛ يحلّ محلّ البند المؤجل RK-م): مزامنة مدرسة الركيزة عبر واجهة التصدير (schema_version 2)
-- باتجاه واحد (الركيزة ← سفراء): الشعب، والمحفّظون، والطلاب وتسجيلاتهم، والحضور.
-- • الإعداد في «الإعدادات ← التكامل مع الركيزة» (settings.rakeeza): الرابط، ومفتاح anon العام، ومفتاح التكامل مشفّراً في خادم Next.js
--   (كنمط مفتاح الذكاء D225: لا يعود للمتصفح، والمشفَّر لـ service_role وحده)، والمركز الهدف، والتشغيل.
-- • المحرّك في خادم Next.js (دور الخدمة) يسحب الصفحات ويمرّرها لدوال admin_rakeeza_* هنا، والكتابة باسم «المنفّذ»
--   (من ضغط «مزامنة الآن»، أو من ضبط المفتاح للتشغيل اليومي) ليظهر في سجل التعديلات.
-- • الطلاب: الهوية المطابقة تماماً ← ربط آلي؛ الشبيه بالاسم أو الجوال ← مراجعة في صفحة التكامل؛ ولا شبيه ← طالب جديد.
--   والركيزة تغلب في البيانات (الفارغ عندهم لا يمحو ما عندنا). لا يُحذف طالب من سفراء: الحذف عندهم ينهي التسجيلات.
-- • الحضور: الركيزة تغلب، والمحذوف عندهم يُحذف هنا. «متأخر» و«بعذر» يُحفظان حاضراً (قاعدة الحالتين) مع الأصل في الملاحظة.

-- ── الجداول (private: خارج PostgREST، وبلا audit_row فلا يقع المفتاح المشفَّر في سجل التعديلات) ──
create table private.rakeeza_settings (
  id boolean primary key default true check (id),
  enabled boolean not null default false,
  base_url text check (base_url ~ '^https://[a-z0-9][a-z0-9-]{1,62}\.supabase\.co$'),
  anon_key text check (anon_key ~ '^[A-Za-z0-9._-]+$' and char_length(anon_key) between 20 and 2000),
  key_enc text check (key_enc ~ '^v1:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+$'),
  key_last4 text check (key_last4 ~ '^[\x21-\x7e]{1,4}$'),
  key_set_at timestamptz,
  key_set_by uuid references public.profiles (id),
  center_id uuid references public.centers (id),
  last_seq bigint not null default 0 check (last_seq >= 0),
  cursors jsonb not null default '{}' check (jsonb_typeof(cursors) = 'object'),
  running_run uuid,
  running_since timestamptz,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  check ((key_enc is null) = (key_last4 is null)),
  check (not enabled or (key_enc is not null and base_url is not null and anon_key is not null and center_id is not null))
);
insert into private.rakeeza_settings (id, center_id) values (true, (select c.id from public.centers c where c.code = 'RKZ3'));
revoke all on private.rakeeza_settings from public, anon, authenticated;

-- الربط بين معرّفات الركيزة وسفراء. status: linked مربوط، review ينتظر قرار المدير، skipped تخطٍّ دائم، create «أنشئه» بقرار المدير
create table private.rakeeza_links (
  kind text not null check (kind in ('teacher', 'section', 'student', 'enrollment', 'attendance')),
  rakeeza_id uuid not null,
  sufraa_id uuid,
  status text not null default 'linked' check (status in ('linked', 'review', 'skipped', 'create')),
  data jsonb not null default '{}' check (jsonb_typeof(data) = 'object'),
  updated_at timestamptz not null default now(),
  primary key (kind, rakeeza_id),
  check (status <> 'linked' or sufraa_id is not null)
);
create index rakeeza_links_sufraa_idx on private.rakeeza_links (kind, sufraa_id);
revoke all on private.rakeeza_links from public, anon, authenticated;

create table private.rakeeza_runs (
  id uuid primary key default gen_random_uuid(),
  trigger text not null check (trigger in ('manual', 'timer')),
  started_by uuid references public.profiles (id),
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status text not null default 'running' check (status in ('running', 'ok', 'failed')),
  counts jsonb not null default '{}',
  errors jsonb not null default '[]',
  check ((status = 'running') = (finished_at is null))
);
create index rakeeza_runs_started_idx on private.rakeeza_runs (started_at desc);
revoke all on private.rakeeza_runs from public, anon, authenticated;

-- ── أدوات ──
-- الكتابة باسم المنفّذ (stamp وaudit_row يقرآن auth.uid())؛ محلية للمعاملة
create function private.rakeeza_as(p_actor uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_actor is null or not exists (select 1 from public.profiles p where p.id = p_actor and p.account_kind = 'staff') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_no_actor'));
  end if;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_actor, 'role', 'authenticated', 'aal', 'aal2')::text, true);
end
$$;

-- جوال العقد (00…) ← الصيغة المحفوظة (+…)؛ غير الصالح null
create function private.rakeeza_e164(p text) returns text
language sql immutable set search_path = '' as $$
  select case when d ~ '^[1-9][0-9]{6,14}$' then '+' || d end
  from (select regexp_replace(regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g'), '^00', '') as d) x
$$;

-- آخر 9 أرقام للمطابقة بين صيغ الجوال المختلفة (محلية ودولية)
create function private.rakeeza_phone_key(p text) returns text
language sql immutable set search_path = '' as $$
  select case when char_length(d) >= 9 then right(d, 9) end
  from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') as d) x
$$;

-- الاسم الموحَّد للشعبة: «اللغة العربية - الأول أ» و«الأول أ» سواء
create function private.rakeeza_section_key(p text) returns text
language sql immutable set search_path = '' as $$
  select private.norm_ar_name(regexp_replace(coalesce(p, ''), '^.*\s[-–]\s', ''))
$$;

create function private.require_settings_rakeeza() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null or not private.has_permission('settings.rakeeza', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.rakeeza'));
  end if;
end
$$;

-- ── العرض ──
create function private.rakeeza_settings_view() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'enabled', s.enabled,
    'base_url', s.base_url,
    'anon_key', s.anon_key,
    'has_key', s.key_enc is not null,
    'key_last4', s.key_last4,
    'key_set_at', s.key_set_at,
    'key_set_by', (select p.full_name from public.profiles p where p.id = s.key_set_by),
    'center_id', s.center_id,
    'center_name', (select c.name from public.centers c where c.id = s.center_id),
    'last_seq', s.last_seq,
    'running', s.running_since is not null and s.running_since > now() - interval '30 minutes',
    'pending', (select coalesce(jsonb_object_agg(k.kind, k.n), '{}') from (
                  select l.kind, count(*) as n from private.rakeeza_links l where l.status = 'review' group by l.kind) k))
  from private.rakeeza_settings s where s.id
$$;

create function private.get_rakeeza_settings() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  return private.rakeeza_settings_view();
end
$$;

create function private.set_rakeeza_settings(p_enabled boolean, p_base_url text, p_anon_key text, p_center uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s private.rakeeza_settings;
  v_url text := nullif(rtrim(btrim(coalesce(p_base_url, '')), '/'), '');
  v_anon text := nullif(regexp_replace(coalesce(p_anon_key, ''), '\s', '', 'g'), '');
  v_changed text[] := '{}';
begin
  perform private.require_settings_rakeeza();
  if p_enabled is null
     or (v_url is not null and v_url !~ '^https://[a-z0-9][a-z0-9-]{1,62}\.supabase\.co$')
     or (v_anon is not null and (v_anon !~ '^[A-Za-z0-9._-]+$' or char_length(v_anon) not between 20 and 2000))
     or (p_center is not null and not exists (select 1 from public.centers c where c.id = p_center)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('base_url', 'anon_key', 'center_id')));
  end if;
  select * into s from private.rakeeza_settings where id for update;
  if p_enabled and (s.key_enc is null or v_url is null or v_anon is null or p_center is null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_incomplete'));
  end if;
  if s.enabled is distinct from p_enabled then v_changed := v_changed || 'enabled'::text; end if;
  if s.base_url is distinct from v_url then v_changed := v_changed || 'base_url'::text; end if;
  if s.anon_key is distinct from v_anon then v_changed := v_changed || 'anon_key'::text; end if;
  if s.center_id is distinct from p_center then v_changed := v_changed || 'center_id'::text; end if;
  update private.rakeeza_settings set enabled = p_enabled, base_url = v_url, anon_key = v_anon, center_id = p_center,
    updated_at = now(), updated_by = (select auth.uid()) where id;
  if cardinality(v_changed) > 0 then
    perform audit.log('rakeeza_settings_updated', 'rakeeza_settings', 'rakeeza', null, v_changed,
      jsonb_build_object('enabled', p_enabled, 'base_url', v_url, 'center_id', p_center));
  end if;
  return private.rakeeza_settings_view();
end
$$;

-- المفتاح المشفَّر من مسار الخادم؛ null يحذفه ويوقف المزامنة
create function private.set_rakeeza_key(p_token text, p_last4 text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  if (p_token is null) <> (p_last4 is null)
     or (p_token is not null and (p_token !~ '^v1:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+$' or p_last4 !~ '^[\x21-\x7e]{1,4}$')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('api_key')));
  end if;
  update private.rakeeza_settings set key_enc = p_token, key_last4 = p_last4,
    key_set_at = case when p_token is null then null else now() end,
    key_set_by = case when p_token is null then null else (select auth.uid()) end,
    enabled = case when p_token is null then false else enabled end,
    updated_at = now(), updated_by = (select auth.uid())
  where id;
  perform audit.log(case when p_token is null then 'rakeeza_key_cleared' else 'rakeeza_key_set' end, 'rakeeza_settings', 'rakeeza', null, array['api_key'], '{}'::jsonb);
  return private.rakeeza_settings_view();
end
$$;

-- آخر التشغيلات (للصفحة)
create function private.rakeeza_runs_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'trigger', r.trigger, 'started_at', r.started_at, 'finished_at', r.finished_at,
            'status', r.status, 'counts', r.counts, 'errors', r.errors,
            'started_by', (select p.full_name from public.profiles p where p.id = r.started_by)) order by r.started_at desc)
          from (select * from private.rakeeza_runs order by started_at desc limit 20) r), '[]'::jsonb);
end
$$;

-- قوائم الربط للصفحة: الشعب (مع دورات المركز للاختيار)، والمحفّظون (مع الموظفين)، والطلاب الذين ينتظرون المراجعة
create function private.rakeeza_links_list(p_kind text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
begin
  perform private.require_settings_rakeeza();
  if p_kind not in ('teacher', 'section', 'student') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  return jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object('rakeeza_id', l.rakeeza_id, 'status', l.status, 'sufraa_id', l.sufraa_id, 'data', l.data,
                 'sufraa_name', case l.kind
                    when 'section' then (select c.name from public.circles c where c.id = l.sufraa_id)
                    when 'teacher' then (select p.full_name from public.profiles p where p.id = l.sufraa_id)
                    when 'student' then (select p.full_name from public.students st join public.profiles p on p.id = st.profile_id where st.id = l.sufraa_id) end)
               order by (l.status = 'review') desc, l.data ->> 'program_kind', l.data ->> 'name', l.data ->> 'full_name')
             from private.rakeeza_links l
            where l.kind = p_kind and (p_kind <> 'student' or l.status in ('review', 'create', 'skipped'))), '[]'::jsonb),
    'options', case p_kind
      when 'section' then coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name) order by c.name)
                                      from public.circles c where c.center_id = v_center and c.type = 'course' and c.active), '[]'::jsonb)
      when 'teacher' then coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name)
                                      from public.profiles p where p.account_kind = 'staff' and p.active and p.archived_at is null), '[]'::jsonb)
      else '[]'::jsonb end);
end
$$;

-- قرار المدير في صف ربط: link بهدف، أو create (طالب أو دورة تُنشأ في التشغيل التالي)، أو skip، أو review (إعادة للمراجعة)
create function private.rakeeza_link_set(p_kind text, p_rakeeza_id uuid, p_action text, p_target uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  l private.rakeeza_links;
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
begin
  perform private.require_settings_rakeeza();
  select * into l from private.rakeeza_links where kind = p_kind and rakeeza_id = p_rakeeza_id for update;
  if not found or p_kind not in ('teacher', 'section', 'student') then perform private.raise_error('not_found'); end if;
  if p_kind = 'section' and l.data ->> 'program_kind' = 'hifz_circle' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_hifz_section_is_managed'));
  end if;
  if p_action = 'link' then
    if p_target is null
       or (p_kind = 'section' and not exists (select 1 from public.circles c where c.id = p_target and c.type = 'course' and c.center_id = v_center))
       or (p_kind = 'teacher' and not exists (select 1 from public.profiles p where p.id = p_target and p.account_kind = 'staff'))
       or (p_kind = 'student' and not exists (select 1 from public.students st where st.id = p_target)) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('target')));
    end if;
    if p_kind = 'student' and exists (select 1 from private.rakeeza_links x where x.kind = 'student' and x.sufraa_id = p_target and x.status = 'linked'
                                        and x.rakeeza_id <> p_rakeeza_id and not coalesce((x.data ->> 'deleted')::boolean, false)) then
      perform private.raise_error('conflict', jsonb_build_object('reason', 'rakeeza_student_already_linked'));
    end if;
    -- سجل محذوف أو مدموج عندهم مربوط بالطالب نفسه: يسلّم ربطه
    if p_kind = 'student' then
      update private.rakeeza_links set status = 'skipped', sufraa_id = null, updated_at = now()
       where kind = 'student' and sufraa_id = p_target and status = 'linked' and rakeeza_id <> p_rakeeza_id;
    end if;
    update private.rakeeza_links set status = 'linked', sufraa_id = p_target, updated_at = now() where kind = p_kind and rakeeza_id = p_rakeeza_id;
  elsif p_action = 'create' and p_kind in ('student', 'section') then
    update private.rakeeza_links set status = 'create', sufraa_id = null, updated_at = now() where kind = p_kind and rakeeza_id = p_rakeeza_id;
  elsif p_action = 'skip' then
    update private.rakeeza_links set status = 'skipped', sufraa_id = null, updated_at = now() where kind = p_kind and rakeeza_id = p_rakeeza_id;
  elsif p_action = 'review' then
    update private.rakeeza_links set status = 'review', sufraa_id = null, updated_at = now() where kind = p_kind and rakeeza_id = p_rakeeza_id;
  else
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('action')));
  end if;
  -- قرار ربط جديد: التشغيل التالي يعيد سحب الطلاب والحضور كاملين (من تخطّاهم السحب التزايدي لشعبة لم تكن مربوطة)
  update private.rakeeza_settings set cursors = cursors - 'students' - 'attendance' where id;
  perform audit.log('rakeeza_link_set', 'rakeeza_links', p_kind || ':' || p_rakeeza_id, v_center, array['status', 'sufraa_id'],
    jsonb_build_object('action', p_action, 'target', p_target));
  return jsonb_build_object('ok', true);
end
$$;

-- ── التشغيل (service_role وحده) ──
create function private.admin_rakeeza_runtime() returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.rakeeza_settings_view() || jsonb_build_object('key_enc', s.key_enc, 'cursors', s.cursors, 'key_set_by_id', s.key_set_by)
  from private.rakeeza_settings s where s.id
$$;

-- بداية تشغيل بقفل (لا تشغيلان معاً؛ القفل الأقدم من 30 دقيقة يُعدّ متروكاً). المؤقّت لا يعمل والمزامنة موقوفة
create function private.admin_rakeeza_begin(p_trigger text, p_by uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s private.rakeeza_settings;
  v_run uuid;
  v_actor uuid;
begin
  select * into s from private.rakeeza_settings where id for update;
  if s.key_enc is null or s.base_url is null or s.anon_key is null or s.center_id is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_incomplete'));
  end if;
  if p_trigger = 'timer' and not s.enabled then
    return jsonb_build_object('skipped', 'disabled');
  end if;
  if s.running_since is not null and s.running_since > now() - interval '30 minutes' then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'rakeeza_already_running'));
  end if;
  v_actor := coalesce(p_by, s.key_set_by);
  if v_actor is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_no_actor')); end if;
  -- تشغيل متروك سابق يُعلَّم فاشلاً
  update private.rakeeza_runs set status = 'failed', finished_at = now(), errors = errors || '["انقطع التشغيل قبل اكتماله"]'::jsonb
   where status = 'running';
  insert into private.rakeeza_runs (trigger, started_by) values (p_trigger, p_by) returning id into v_run;
  update private.rakeeza_settings set running_run = v_run, running_since = now() where id;
  return jsonb_build_object('run_id', v_run, 'actor', v_actor, 'center_id', s.center_id, 'cursors', s.cursors, 'last_seq', s.last_seq);
end
$$;

-- نهاية التشغيل: الأعداد والأخطاء، والمؤشرات التي اكتملت خطواتها
create function private.admin_rakeeza_finish(p_run uuid, p_ok boolean, p_counts jsonb, p_errors jsonb, p_cursors jsonb, p_last_seq bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update private.rakeeza_runs set status = case when p_ok then 'ok' else 'failed' end, finished_at = now(),
    counts = coalesce(p_counts, '{}'), errors = coalesce(p_errors, '[]')
   where id = p_run and status = 'running';
  update private.rakeeza_settings set running_run = null, running_since = null,
    cursors = cursors || coalesce(p_cursors, '{}'), last_seq = greatest(last_seq, coalesce(p_last_seq, 0))
   where id and running_run = p_run;
end
$$;

-- ── المحفّظون: مطابقة بالجوال (آخر 9 أرقام) مع جوال الموظف أو واتسابه؛ غير المطابَق أو المتعدد للمراجعة ──
create function private.admin_rakeeza_teachers(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  it jsonb;
  l private.rakeeza_links;
  v_key text;
  v_ids uuid[];
  v_data jsonb;
  n_auto int := 0; n_review int := 0; n_seen int := 0;
begin
  perform private.rakeeza_as(p_actor);
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    n_seen := n_seen + 1;
    v_data := jsonb_build_object('full_name', it ->> 'full_name', 'phone', it ->> 'phone', 'active', coalesce((it ->> 'active')::boolean, false),
                                 'deleted', coalesce((it ->> 'deleted')::boolean, false));
    select * into l from private.rakeeza_links where kind = 'teacher' and rakeeza_id = (it ->> 'id')::uuid for update;
    if found and l.status in ('linked', 'skipped') then
      update private.rakeeza_links set data = v_data, updated_at = now() where kind = 'teacher' and rakeeza_id = l.rakeeza_id;
      continue;
    end if;
    v_key := private.rakeeza_phone_key(it ->> 'phone');
    v_ids := null;
    if v_key is not null then
      select array_agg(distinct p.id) into v_ids
        from public.profiles p left join public.staff_details sd on sd.user_id = p.id
       where p.account_kind = 'staff' and p.archived_at is null
         and (private.rakeeza_phone_key(sd.whatsapp) = v_key or private.rakeeza_phone_key(p.phone) = v_key);
    end if;
    if coalesce(cardinality(v_ids), 0) = 1 then
      insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('teacher', (it ->> 'id')::uuid, v_ids[1], 'linked', v_data || '{"auto":"phone"}')
      on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
      n_auto := n_auto + 1;
    else
      v_data := v_data || jsonb_build_object('candidates', coalesce((
        select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name))
          from public.profiles p
         where p.account_kind = 'staff' and p.archived_at is null
           and (p.id = any (coalesce(v_ids, '{}')) or private.name_matches(p.full_name, it ->> 'full_name'))), '[]'));
      insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('teacher', (it ->> 'id')::uuid, 'review', v_data)
      on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
      n_review := n_review + 1;
    end if;
  end loop;
  return jsonb_build_object('teachers', n_seen, 'teachers_linked', n_auto, 'teachers_review', n_review);
end
$$;

-- أيام الحلقة من العقد (sun..sat) ← circle_schedule_slots (isodow: الاثنين 1 … الأحد 7)، كـ set_circle_schedule بلا فحص صلاحية
create function private.rakeeza_set_days(p_circle uuid, p_days jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_days int[];
  d int;
begin
  if p_days is null or jsonb_typeof(p_days) <> 'array' then return; end if;
  select coalesce(array_agg(distinct x), '{}') into v_days
    from (select case value when 'mon' then 1 when 'tue' then 2 when 'wed' then 3 when 'thu' then 4
                            when 'fri' then 5 when 'sat' then 6 when 'sun' then 7 end as x
            from jsonb_array_elements_text(p_days)) y where x is not null;
  delete from public.circle_schedule_slots where circle_id = p_circle and valid_to is null and weekday <> all (v_days) and valid_from >= current_date;
  update public.circle_schedule_slots set valid_to = current_date - 1 where circle_id = p_circle and valid_to is null and weekday <> all (v_days);
  foreach d in array v_days loop
    if not exists (select 1 from public.circle_schedule_slots where circle_id = p_circle and weekday = d and valid_to is null) then
      insert into public.circle_schedule_slots (circle_id, weekday, valid_from) values (p_circle, d, current_date);
    end if;
  end loop;
end
$$;

-- المحفّظ الرئيسي لحلقة (كـ assign_circle_teacher بلا فحص صلاحية)؛ ويُضاف معلماً في مركز الحلقة إن لم يكن (شرط circle_teachers_check)
create function private.rakeeza_main_teacher(p_circle uuid, p_user uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_center uuid := (select c.center_id from public.circles c where c.id = p_circle);
begin
  if exists (select 1 from public.circle_teachers t where t.circle_id = p_circle and t.kind = 'main' and t.valid_to is null and t.user_id = p_user) then
    return false;
  end if;
  if not exists (select 1 from public.center_memberships m where m.user_id = p_user and m.center_id = v_center and m.role = 'teacher' and m.active) then
    insert into public.center_memberships (user_id, center_id, role) values (p_user, v_center, 'teacher');
  end if;
  update public.circle_teachers set valid_to = greatest(valid_from, current_date - 1)
   where circle_id = p_circle and kind = 'main' and valid_to is null;
  delete from public.circle_teachers where circle_id = p_circle and user_id = p_user and valid_to is null;
  insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values (p_circle, p_user, 'main', current_date);
  return true;
end
$$;

-- ── الشعب: «قراءة عربية» ← دورات المركز القائمة (بالاسم، أو بقرار المدير)، و«تحفيظ القرآن الكريم» ← حلقة تحفيظ لكل شعبة ──
create function private.admin_rakeeza_programs(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
  v_c02 uuid := (select pr.id from public.programs pr where pr.code = 'C02');
  prog jsonb;
  sec jsonb;
  l private.rakeeza_links;
  v_found boolean;
  v_kind text;
  v_active boolean;
  v_data jsonb;
  v_circle uuid;
  v_ids uuid[];
  v_name text;
  v_teacher uuid;
  n_hifz_new int := 0; n_hifz_upd int := 0; n_course_auto int := 0; n_course_review int := 0; n_course_new int := 0; n_teach int := 0; n_sections int := 0;
begin
  perform private.rakeeza_as(p_actor);
  for prog in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    v_kind := prog ->> 'kind';
    for sec in select * from jsonb_array_elements(coalesce(prog -> 'sections', '[]')) loop
      n_sections := n_sections + 1;
      v_active := coalesce((sec ->> 'active')::boolean, false) and not coalesce((sec ->> 'deleted')::boolean, false)
                  and not coalesce((prog ->> 'deleted')::boolean, false);
      v_data := jsonb_build_object('program_kind', v_kind, 'program_id', prog ->> 'id', 'program_name', prog ->> 'name', 'name', sec ->> 'name',
                                   'active', v_active, 'teacher_id', sec ->> 'teacher_id', 'days', sec -> 'days');
      select * into l from private.rakeeza_links where kind = 'section' and rakeeza_id = (sec ->> 'id')::uuid for update;
      v_found := found;

      if v_kind = 'hifz_circle' then
        v_name := left('تحفيظ - ' || btrim(sec ->> 'name'), 120);
        if not v_found or l.sufraa_id is null then
          if not v_active then
            insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', (sec ->> 'id')::uuid, 'skipped', v_data)
            on conflict (kind, rakeeza_id) do update set data = excluded.data, updated_at = now();
            continue;
          end if;
          insert into public.circles (center_id, name, type, gender, delivery_mode) values (v_center, v_name, 'hifz', 'mixed', 'in_person')
          returning id into v_circle;
          insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('section', (sec ->> 'id')::uuid, v_circle, 'linked', v_data)
          on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
          n_hifz_new := n_hifz_new + 1;
        else
          v_circle := l.sufraa_id;
          update public.circles set name = v_name, active = v_active
           where id = v_circle and (name is distinct from v_name or active is distinct from v_active);
          if found then n_hifz_upd := n_hifz_upd + 1; end if;
          update private.rakeeza_links set data = v_data, updated_at = now() where kind = 'section' and rakeeza_id = l.rakeeza_id;
        end if;
        if v_active then
          perform private.rakeeza_set_days(v_circle, sec -> 'days');
          v_teacher := (select t.sufraa_id from private.rakeeza_links t where t.kind = 'teacher' and t.rakeeza_id = nullif(sec ->> 'teacher_id', '')::uuid and t.status = 'linked');
          if v_teacher is not null and private.rakeeza_main_teacher(v_circle, v_teacher) then n_teach := n_teach + 1; end if;
        end if;
        continue;
      end if;

      -- «قراءة عربية»: الربط القائم أو قرار المدير يبقى، و«أنشئ» تُنشأ له دورة باسم «اللغة العربية - <الشعبة>»
      if v_found and l.status = 'create' then
        insert into public.circles (center_id, name, type, gender, delivery_mode, program_id)
        values (v_center, left('اللغة العربية - ' || btrim(sec ->> 'name'), 120), 'course', 'mixed', 'in_person', v_c02)
        returning id into v_circle;
        update private.rakeeza_links set status = 'linked', sufraa_id = v_circle, data = v_data, updated_at = now() where kind = 'section' and rakeeza_id = l.rakeeza_id;
        n_course_new := n_course_new + 1;
        continue;
      end if;
      if v_found and l.status in ('linked', 'skipped') then
        update private.rakeeza_links set data = v_data, updated_at = now() where kind = 'section' and rakeeza_id = l.rakeeza_id;
        continue;
      end if;
      -- آلياً: اسم الشعبة = ما بعد «-» في اسم الدورة؛ وإلا الصف وحده إن كانت شعبته الوحيدة في الركيزة («الرابع» ← «الرابع أ»)
      select array_agg(c.id) into v_ids from public.circles c
       where c.center_id = v_center and c.type = 'course' and c.active
         and private.rakeeza_section_key(c.name) = private.rakeeza_section_key(sec ->> 'name');
      if coalesce(cardinality(v_ids), 0) = 0
         and (select count(*) from jsonb_array_elements(prog -> 'sections') o
               where regexp_replace(private.norm_ar_name(o ->> 'name'), ' [^ ]$', '') = regexp_replace(private.norm_ar_name(sec ->> 'name'), ' [^ ]$', '')) = 1 then
        select array_agg(c.id) into v_ids from public.circles c
         where c.center_id = v_center and c.type = 'course' and c.active
           and private.rakeeza_section_key(c.name) = regexp_replace(private.norm_ar_name(sec ->> 'name'), ' [^ ]$', '');
      end if;
      if coalesce(cardinality(v_ids), 0) = 1 then
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('section', (sec ->> 'id')::uuid, v_ids[1], 'linked', v_data || '{"auto":"name"}')
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
        n_course_auto := n_course_auto + 1;
      else
        insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', (sec ->> 'id')::uuid, 'review', v_data)
        on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
        n_course_review := n_course_review + 1;
      end if;
    end loop;
  end loop;
  return jsonb_build_object('sections', n_sections, 'hifz_created', n_hifz_new, 'hifz_updated', n_hifz_upd, 'courses_linked', n_course_auto,
                            'courses_created', n_course_new, 'courses_review', n_course_review, 'teachers_assigned', n_teach);
end
$$;

-- ── الطالب: تطبيق بيانات الركيزة وتسجيلاتها على طالب مربوط (الركيزة تغلب؛ الفارغ عندهم لا يمحو) ──
create function private.rakeeza_apply_student(p_student uuid, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.students;
  pr public.profiles;
  e jsonb;
  v_sec private.rakeeza_links;
  v_el private.rakeeza_links;
  v_enr public.enrollments;
  v_circle uuid;
  v_active_circles uuid[] := '{}';
  v_warn jsonb := '[]';
  v_name text := btrim(coalesce(p_item ->> 'full_name', ''));
  v_gender text := case p_item ->> 'gender' when 'male' then 'm' when 'female' then 'f' end;
  v_birth date := nullif(p_item ->> 'birth_date', '')::date;
  v_hash text := nullif(p_item ->> 'id_hash', '');
  v_phone text := private.rakeeza_e164(p_item ->> 'phone');
  v_gphone text := private.rakeeza_e164(p_item ->> 'guardian_phone');
  v_deleted boolean := coalesce((p_item ->> 'deleted')::boolean, false);
  v_expelled boolean := false;
  v_start date;
  v_end date;
  n_enrolled int := 0; n_ended int := 0; n_profile int := 0;
begin
  select * into s from public.students where id = p_student for update;
  select * into pr from public.profiles where id = s.profile_id for update;

  -- البيانات الشخصية
  update public.profiles p set
      full_name = case when char_length(v_name) between 2 and 120 then v_name else p.full_name end,
      birth_date = coalesce(v_birth, p.birth_date),
      gender = coalesce(v_gender, p.gender)
   where p.id = pr.id
     and ((char_length(v_name) between 2 and 120 and p.full_name is distinct from v_name)
          or (v_birth is not null and p.birth_date is distinct from v_birth)
          or (v_gender is not null and p.gender is distinct from v_gender));
  if found then n_profile := 1; end if;
  if v_hash is not null and pr.national_id_hash is distinct from v_hash then
    if pr.national_id_hash is null and not exists (select 1 from public.profiles x where x.national_id_hash = v_hash) then
      update public.profiles set national_id_enc = convert_to(p_item ->> 'id_enc', 'UTF8'), national_id_last4 = p_item ->> 'id_last4', national_id_hash = v_hash
       where id = pr.id;
      n_profile := 1;
    else
      -- الهوية اسم الدخول (D170): تغييرها من صفحة الطالب لا من المزامنة
      v_warn := v_warn || jsonb_build_array('رقم الهوية في الركيزة يختلف عن سفراء (لم يُغيَّر)');
    end if;
  end if;
  insert into public.student_details (student_id, whatsapp, guardian_phone) values (p_student, v_phone, v_gphone)
  on conflict (student_id) do update set whatsapp = coalesce(excluded.whatsapp, public.student_details.whatsapp),
                                         guardian_phone = coalesce(excluded.guardian_phone, public.student_details.guardian_phone)
   where (excluded.whatsapp is not null and public.student_details.whatsapp is distinct from excluded.whatsapp)
      or (excluded.guardian_phone is not null and public.student_details.guardian_phone is distinct from excluded.guardian_phone);
  if found then n_profile := 1; end if;

  -- الحلقات التي يبقى فيها الطالب نشطاً حسب الركيزة
  if not v_deleted then
    select coalesce(array_agg(distinct x.sufraa_id), '{}') into v_active_circles
      from jsonb_array_elements(coalesce(p_item -> 'enrollments', '[]')) en
      join private.rakeeza_links x on x.kind = 'section' and x.rakeeza_id = (en ->> 'section_id')::uuid and x.status = 'linked'
     where en ->> 'status' = 'active';
  end if;

  for e in select * from jsonb_array_elements(coalesce(p_item -> 'enrollments', '[]')) loop
    v_sec := null;
    select * into v_sec from private.rakeeza_links where kind = 'section' and rakeeza_id = (e ->> 'section_id')::uuid;
    v_circle := case when found and v_sec.status = 'linked' then v_sec.sufraa_id end;
    v_start := least(coalesce((e ->> 'enrolled_at')::timestamptz::date, current_date), current_date);
    v_end := least(coalesce((e ->> 'ended_at')::timestamptz::date, current_date), current_date);
    v_enr := null;
    select * into v_el from private.rakeeza_links where kind = 'enrollment' and rakeeza_id = (e ->> 'id')::uuid;
    if found and v_el.sufraa_id is not null then
      select * into v_enr from public.enrollments where id = v_el.sufraa_id for update;
    end if;
    if e ->> 'status' = 'expelled' then v_expelled := true; end if;

    if e ->> 'status' = 'active' and not v_deleted then
      if v_circle is null then
        v_warn := v_warn || jsonb_build_array('شعبة غير مربوطة: ' || coalesce(v_sec.data ->> 'name', e ->> 'section_id'));
        continue;
      end if;
      -- تغيّر ربط الشعبة بعد التسجيل: يُنهى القديم
      if v_enr.id is not null and v_enr.status = 'active' and v_enr.circle_id <> v_circle and not (v_enr.circle_id = any (v_active_circles)) then
        update public.enrollments set status = 'ended', end_date = greatest(start_date, current_date) where id = v_enr.id;
        v_enr := null;
      end if;
      if v_enr.id is null or v_enr.status <> 'active' or v_enr.circle_id <> v_circle then
        select * into v_enr from public.enrollments where student_id = p_student and circle_id = v_circle and status = 'active';
        if not found then
          if s.status <> 'active' then
            update public.students set status = 'active', left_at = null where id = p_student returning * into s;
          end if;
          insert into public.enrollments (student_id, circle_id, start_date, status) values (p_student, v_circle, v_start, 'active') returning * into v_enr;
          n_enrolled := n_enrolled + 1;
        end if;
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status) values ('enrollment', (e ->> 'id')::uuid, v_enr.id, 'linked')
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', updated_at = now();
      end if;
    else
      -- منتهٍ عندهم (نقل/انسحاب/فصل/إكمال، أو حذف الطالب): يُنهى المقابل هنا إن لم تبقَ الحلقة نشطة له
      if v_enr.id is null and v_circle is not null and not (v_circle = any (v_active_circles)) then
        select * into v_enr from public.enrollments where student_id = p_student and circle_id = v_circle and status = 'active';
      end if;
      if v_enr.id is not null and v_enr.status = 'active' and not (v_enr.circle_id = any (v_active_circles)) then
        update public.enrollments set status = case when e ->> 'status' = 'transferred' then 'transferred' else 'ended' end,
          end_date = greatest(start_date, v_end)
         where id = v_enr.id;
        n_ended := n_ended + 1;
      end if;
      if v_enr.id is not null then
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status) values ('enrollment', (e ->> 'id')::uuid, v_enr.id, 'linked')
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', updated_at = now();
      end if;
    end if;
  end loop;

  -- حالة الطالب: لا تسجيل نشط عند الركيزة ولا في أي حلقة أخرى ← منقطع أو مفصول
  if cardinality(v_active_circles) = 0 and s.status = 'active'
     and not exists (select 1 from public.enrollments x where x.student_id = p_student and x.status = 'active') then
    update public.students set status = case when v_expelled and not v_deleted then 'expelled' else 'left' end, left_at = current_date
     where id = p_student;
  end if;

  return jsonb_build_object('enrolled', n_enrolled, 'ended', n_ended, 'profile', n_profile, 'warnings', v_warn);
end
$$;

-- عرض الطالب في قائمة المراجعة (بلا الهوية كاملة)
create function private.rakeeza_student_display(p_item jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('full_name', p_item ->> 'full_name', 'birth_date', p_item ->> 'birth_date', 'gender', p_item ->> 'gender',
    'id_last4', p_item ->> 'id_last4', 'phone_last4', right(p_item ->> 'phone', 4), 'guardian_name', p_item ->> 'guardian_name',
    'guardian_phone_last4', right(p_item ->> 'guardian_phone', 4), 'guardian_relation', p_item -> 'extra' ->> 'guardian_relation',
    'deleted', coalesce((p_item ->> 'deleted')::boolean, false), 'merged_into', p_item ->> 'merged_into',
    'sections', (select coalesce(jsonb_agg(distinct x.data ->> 'name'), '[]') from jsonb_array_elements(coalesce(p_item -> 'enrollments', '[]')) en
                   join private.rakeeza_links x on x.kind = 'section' and x.rakeeza_id = (en ->> 'section_id')::uuid
                  where en ->> 'status' = 'active'))
$$;

-- الطلاب: ربط بالمعرّف المحفوظ ← بصمة الهوية (آلياً) ← مراجعة (شبيه بالاسم أو الجوال) ← إنشاء (يعيد قائمة ينشئ الخادم حساباتها)
create function private.admin_rakeeza_students(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
  it jsonb;
  l private.rakeeza_links;
  v_rid uuid;
  v_sid uuid;
  v_ids uuid[];
  v_hash text;
  v_user text;
  v_cands jsonb;
  v_res jsonb;
  v_reason text;
  v_create jsonb := '[]';
  v_errors jsonb := '[]';
  v_warn jsonb := '[]';
  n_seen int := 0; n_linked int := 0; n_auto int := 0; n_review int := 0; n_skip int := 0; n_enr int := 0; n_end int := 0; n_upd int := 0;
begin
  perform private.rakeeza_as(p_actor);
  -- review_candidates تقرأ من هذا الجدول المؤقت (D184، كما تبنيه students_form_run)، مرة واحدة للدفعة
  drop table if exists pg_temp.sf_names;
  create temp table sf_names on commit drop as
    select x.*, cardinality(x.tk) as ntok, x.tk[1] as first_tok, x.tk[cardinality(x.tk)] as last_tok, replace(x.nm, ' ', '') as sq from (
      select s.id, s.home_center_id as center, private.norm_ar_name(p.full_name) as nm, p.birth_date as birth, p.full_name,
             regexp_split_to_array(private.norm_ar_name(p.full_name), ' ') as tk
        from public.students s join public.profiles p on p.id = s.profile_id) x;
  create index on pg_temp.sf_names (center);
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    n_seen := n_seen + 1;
    v_rid := (it ->> 'id')::uuid;
    v_hash := nullif(it ->> 'id_hash', '');
    v_user := nullif(it ->> 'username', '');
    v_sid := null;
    select * into l from private.rakeeza_links where kind = 'student' and rakeeza_id = v_rid for update;
    if found and l.status = 'linked' then
      v_sid := l.sufraa_id;
    elsif found and l.status = 'skipped' then
      n_skip := n_skip + 1;
      continue;
    elsif found and l.status = 'create' then
      if v_user is not null and not exists (select 1 from public.profiles p where p.username = v_user) and not coalesce((it ->> 'deleted')::boolean, false) then
        v_create := v_create || jsonb_build_array(jsonb_build_object('rakeeza_id', v_rid, 'username', v_user));
      else
        update private.rakeeza_links set status = 'review', data = private.rakeeza_student_display(it) || jsonb_build_object('candidates', '[]'::jsonb,
          'reason', case when v_user is null then 'لا رقم هوية صالحاً (9 أو 14 رقماً) لاسم الدخول' else 'رقم الهوية اسم دخول لحساب آخر' end), updated_at = now()
         where kind = 'student' and rakeeza_id = v_rid;
        n_review := n_review + 1;
      end if;
      continue;
    else
      -- جديد أو ينتظر المراجعة: يُعاد تقييمه في كل تشغيل
      if coalesce((it ->> 'deleted')::boolean, false) then continue; end if;
      if v_hash is not null then
        select array_agg(st.id) into v_ids from public.students st join public.profiles p on p.id = st.profile_id where p.national_id_hash = v_hash;
        -- السجل المحذوف أو المدموج عندهم يسلّم ربطه للسجل الباقي بالهوية نفسها (export_admin_mark_merged)
        if coalesce(cardinality(v_ids), 0) = 1
           and not exists (select 1 from private.rakeeza_links x where x.kind = 'student' and x.sufraa_id = v_ids[1] and x.status = 'linked'
                             and not coalesce((x.data ->> 'deleted')::boolean, false)) then
          v_sid := v_ids[1];
          update private.rakeeza_links set status = 'skipped', sufraa_id = null, updated_at = now()
           where kind = 'student' and sufraa_id = v_sid and status = 'linked' and rakeeza_id <> v_rid;
          insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('student', v_rid, v_sid, 'linked', jsonb_build_object('auto', 'national_id'))
          on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
          n_auto := n_auto + 1;
        end if;
      end if;
      if v_sid is null then
        v_cands := private.review_candidates(v_center, it ->> 'full_name', nullif(it ->> 'birth_date', '')::date, v_hash);
        -- وشبيه بالجوال (الطالب أو ولي الأمر)
        v_cands := v_cands || coalesce((
          select jsonb_agg(jsonb_build_object('student_id', st.id, 'full_name', p.full_name, 'birth_date', p.birth_date, 'center_name', ce.name,
                   'center_id', st.home_center_id, 'same_center', st.home_center_id = v_center, 'match', 'phone', 'rank', 5))
            from public.student_details sd join public.students st on st.id = sd.student_id
            join public.profiles p on p.id = st.profile_id join public.centers ce on ce.id = st.home_center_id
           where ((private.rakeeza_e164(it ->> 'phone') is not null and sd.whatsapp = private.rakeeza_e164(it ->> 'phone'))
               or (private.rakeeza_e164(it ->> 'guardian_phone') is not null and sd.guardian_phone = private.rakeeza_e164(it ->> 'guardian_phone')))
             and not (v_cands @> jsonb_build_array(jsonb_build_object('student_id', st.id)))), '[]'::jsonb);
        v_reason := case
          when jsonb_array_length(v_cands) > 0 then 'يشبه طالباً قائماً بالاسم أو الجوال: اربطه أو أنشئه جديداً'
          when v_user is null then 'لا رقم هوية صالحاً (9 أو 14 رقماً) لاسم الدخول: اربطه بطالب قائم أو تخطَّه'
          when exists (select 1 from public.profiles p where p.username = v_user) then 'رقم الهوية اسم دخول لحساب آخر'
          when v_hash is not null and coalesce(cardinality(v_ids), 0) > 1 then 'رقم الهوية لأكثر من طالب'
          when v_hash is not null and coalesce(cardinality(v_ids), 0) = 1 then 'طالب الهوية نفسها مربوط بسجل آخر في الركيزة (مكرر؟)'
          end;
        if v_reason is not null then
          insert into private.rakeeza_links (kind, rakeeza_id, status, data)
          values ('student', v_rid, 'review', private.rakeeza_student_display(it) || jsonb_build_object('candidates', v_cands, 'reason', v_reason))
          on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
          n_review := n_review + 1;
        else
          v_create := v_create || jsonb_build_array(jsonb_build_object('rakeeza_id', v_rid, 'username', v_user));
        end if;
        continue;
      end if;
    end if;

    begin
      v_res := private.rakeeza_apply_student(v_sid, it);
      update private.rakeeza_links set data = (data - 'candidates' - 'reason') || jsonb_build_object('full_name', it ->> 'full_name',
               'guardian_name', it ->> 'guardian_name', 'guardian_relation', it -> 'extra' ->> 'guardian_relation',
               'deleted', coalesce((it ->> 'deleted')::boolean, false), 'merged_into', it ->> 'merged_into'), updated_at = now()
       where kind = 'student' and rakeeza_id = v_rid;
      n_linked := n_linked + 1;
      n_enr := n_enr + (v_res ->> 'enrolled')::int;
      n_end := n_end + (v_res ->> 'ended')::int;
      n_upd := n_upd + (v_res ->> 'profile')::int;
      if jsonb_array_length(v_res -> 'warnings') > 0 then
        v_warn := v_warn || jsonb_build_array(jsonb_build_object('name', it ->> 'full_name', 'messages', v_res -> 'warnings'));
      end if;
    exception when others then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object('name', it ->> 'full_name', 'message', sqlerrm, 'detail', nullif(sqlstate, '')));
    end;
  end loop;
  return jsonb_build_object('counts', jsonb_build_object('students', n_seen, 'students_linked', n_linked, 'students_auto', n_auto,
            'students_review', n_review, 'students_skipped', n_skip, 'students_updated', n_upd, 'enrolled', n_enr, 'ended', n_end),
         'create', v_create, 'errors', v_errors, 'warnings', v_warn);
end
$$;

-- طالب جديد (حساب Auth أنشأه الخادم قبلها باسم دخول = الهوية): profile + students + الربط، ثم التطبيق
create function private.admin_rakeeza_create_student(p_actor uuid, p_user uuid, p_username text, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
  v_rid uuid := (p_item ->> 'id')::uuid;
  v_hash text := nullif(p_item ->> 'id_hash', '');
  v_student uuid;
  v_res jsonb;
begin
  perform private.rakeeza_as(p_actor);
  if p_username is null or p_username !~ '^[0-9]{9}$|^[0-9]{14}$' or v_hash is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  if exists (select 1 from private.rakeeza_links x where x.kind = 'student' and x.rakeeza_id = v_rid and x.status = 'linked') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'rakeeza_student_already_linked'));
  end if;
  insert into public.profiles (id, full_name, account_kind, username, gender, birth_date, must_change_password, national_id_enc, national_id_last4, national_id_hash)
  values (p_user, btrim(p_item ->> 'full_name'), 'student', p_username,
          case p_item ->> 'gender' when 'male' then 'm' when 'female' then 'f' end, nullif(p_item ->> 'birth_date', '')::date, true,
          convert_to(p_item ->> 'id_enc', 'UTF8'), p_item ->> 'id_last4', v_hash);
  insert into public.students (profile_id, home_center_id) values (p_user, v_center) returning id into v_student;
  insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('student', v_rid, v_student, 'linked', jsonb_build_object('created', true))
  on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
  perform audit.log('student_created_from_rakeeza', 'students', v_student::text, v_center, null, jsonb_build_object('rakeeza_id', v_rid));
  v_res := private.rakeeza_apply_student(v_student, p_item);
  update private.rakeeza_links set data = data || jsonb_build_object('full_name', p_item ->> 'full_name', 'guardian_name', p_item ->> 'guardian_name',
           'guardian_relation', p_item -> 'extra' ->> 'guardian_relation')
   where kind = 'student' and rakeeza_id = v_rid;
  return v_res || jsonb_build_object('student_id', v_student);
end
$$;

-- ── الحضور: الركيزة تغلب، والمحذوف عندهم يُحذف هنا. لا حضور لحلقات التحفيظ من الركيزة (حضور الشعبة = دوام المدرسة) ──
create function private.admin_rakeeza_attendance(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  it jsonb;
  v_student uuid;
  v_circle uuid;
  v_status text;
  v_note text;
  v_id uuid;
  n_seen int := 0; n_written int := 0; n_deleted int := 0; n_unlinked int := 0; n_same int := 0;
begin
  perform private.rakeeza_as(p_actor);
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    n_seen := n_seen + 1;
    v_student := (select x.sufraa_id from private.rakeeza_links x where x.kind = 'student' and x.rakeeza_id = (it ->> 'student_id')::uuid and x.status = 'linked');
    v_circle := (select x.sufraa_id from private.rakeeza_links x join public.circles c on c.id = x.sufraa_id
                  where x.kind = 'section' and x.rakeeza_id = (it ->> 'section_id')::uuid and x.status = 'linked' and c.type = 'course');
    if v_student is null or v_circle is null then
      n_unlinked := n_unlinked + 1;
      continue;
    end if;
    if coalesce((it ->> 'deleted')::boolean, false) then
      delete from public.student_attendance where student_id = v_student and circle_id = v_circle and work_date = (it ->> 'date')::date;
      if found then n_deleted := n_deleted + 1; end if;
      continue;
    end if;
    v_status := case when it ->> 'status' = 'absent' then 'absent' else 'present' end;
    v_id := null;
    v_note := left(nullif(concat_ws(' ', case it ->> 'status' when 'late' then '(الركيزة: متأخر)' when 'excused' then '(الركيزة: بعذر)' end,
                                       nullif(btrim(it ->> 'note'), '')), ''), 500);
    insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, note, entered_by)
    values (v_student, v_circle, (select c.center_id from public.circles c where c.id = v_circle), (it ->> 'date')::date, v_status, v_note, p_actor)
    on conflict (student_id, circle_id, work_date) do update set status = excluded.status, note = excluded.note, entered_by = excluded.entered_by, entered_at = now()
     where public.student_attendance.status is distinct from excluded.status or public.student_attendance.note is distinct from excluded.note
    returning id into v_id;
    if v_id is null then
      n_same := n_same + 1;
    else
      n_written := n_written + 1;
      insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status) values ('attendance', (it ->> 'id')::uuid, v_id, 'linked')
      on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', updated_at = now();
    end if;
  end loop;
  return jsonb_build_object('attendance', n_seen, 'attendance_written', n_written, 'attendance_unchanged', n_same,
                            'attendance_deleted', n_deleted, 'attendance_unlinked', n_unlinked);
end
$$;

-- ── الصلاحيات والأغلفة ──
revoke all on function private.rakeeza_as(uuid), private.rakeeza_e164(text), private.rakeeza_phone_key(text), private.rakeeza_section_key(text),
  private.require_settings_rakeeza(), private.rakeeza_settings_view(), private.get_rakeeza_settings(), private.set_rakeeza_settings(boolean, text, text, uuid),
  private.set_rakeeza_key(text, text), private.rakeeza_runs_list(), private.rakeeza_links_list(text), private.rakeeza_link_set(text, uuid, text, uuid),
  private.admin_rakeeza_runtime(), private.admin_rakeeza_begin(text, uuid), private.admin_rakeeza_finish(uuid, boolean, jsonb, jsonb, jsonb, bigint),
  private.admin_rakeeza_teachers(uuid, jsonb), private.rakeeza_set_days(uuid, jsonb), private.rakeeza_main_teacher(uuid, uuid),
  private.admin_rakeeza_programs(uuid, jsonb), private.rakeeza_apply_student(uuid, jsonb), private.rakeeza_student_display(jsonb),
  private.admin_rakeeza_students(uuid, jsonb), private.admin_rakeeza_create_student(uuid, uuid, text, jsonb), private.admin_rakeeza_attendance(uuid, jsonb)
  from public, anon, authenticated;
grant execute on function private.get_rakeeza_settings(), private.set_rakeeza_settings(boolean, text, text, uuid), private.set_rakeeza_key(text, text),
  private.rakeeza_runs_list(), private.rakeeza_links_list(text), private.rakeeza_link_set(text, uuid, text, uuid) to authenticated;
grant execute on function private.admin_rakeeza_runtime(), private.admin_rakeeza_begin(text, uuid), private.admin_rakeeza_finish(uuid, boolean, jsonb, jsonb, jsonb, bigint),
  private.admin_rakeeza_teachers(uuid, jsonb), private.admin_rakeeza_programs(uuid, jsonb), private.admin_rakeeza_students(uuid, jsonb),
  private.admin_rakeeza_create_student(uuid, uuid, text, jsonb), private.admin_rakeeza_attendance(uuid, jsonb) to service_role;

create function public.get_rakeeza_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_rakeeza_settings() $$;
create function public.set_rakeeza_settings(p_enabled boolean, p_base_url text, p_anon_key text, p_center uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_rakeeza_settings(p_enabled, p_base_url, p_anon_key, p_center) $$;
create function public.set_rakeeza_key(p_token text, p_last4 text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_rakeeza_key(p_token, p_last4) $$;
create function public.rakeeza_runs_list() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rakeeza_runs_list() $$;
create function public.rakeeza_links_list(p_kind text) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rakeeza_links_list(p_kind) $$;
create function public.rakeeza_link_set(p_kind text, p_rakeeza_id uuid, p_action text, p_target uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.rakeeza_link_set(p_kind, p_rakeeza_id, p_action, p_target) $$;

create function public.admin_rakeeza_runtime() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.admin_rakeeza_runtime() $$;
create function public.admin_rakeeza_begin(p_trigger text, p_by uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_begin(p_trigger, p_by) $$;
create function public.admin_rakeeza_finish(p_run uuid, p_ok boolean, p_counts jsonb, p_errors jsonb, p_cursors jsonb, p_last_seq bigint) returns void
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_finish(p_run, p_ok, p_counts, p_errors, p_cursors, p_last_seq) $$;
create function public.admin_rakeeza_teachers(p_actor uuid, p_items jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_teachers(p_actor, p_items) $$;
create function public.admin_rakeeza_programs(p_actor uuid, p_items jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_programs(p_actor, p_items) $$;
create function public.admin_rakeeza_students(p_actor uuid, p_items jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_students(p_actor, p_items) $$;
create function public.admin_rakeeza_create_student(p_actor uuid, p_user uuid, p_username text, p_item jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_create_student(p_actor, p_user, p_username, p_item) $$;
create function public.admin_rakeeza_attendance(p_actor uuid, p_items jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_attendance(p_actor, p_items) $$;

revoke all on function public.get_rakeeza_settings(), public.set_rakeeza_settings(boolean, text, text, uuid), public.set_rakeeza_key(text, text),
  public.rakeeza_runs_list(), public.rakeeza_links_list(text), public.rakeeza_link_set(text, uuid, text, uuid),
  public.admin_rakeeza_runtime(), public.admin_rakeeza_begin(text, uuid), public.admin_rakeeza_finish(uuid, boolean, jsonb, jsonb, jsonb, bigint),
  public.admin_rakeeza_teachers(uuid, jsonb), public.admin_rakeeza_programs(uuid, jsonb), public.admin_rakeeza_students(uuid, jsonb),
  public.admin_rakeeza_create_student(uuid, uuid, text, jsonb), public.admin_rakeeza_attendance(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.get_rakeeza_settings(), public.set_rakeeza_settings(boolean, text, text, uuid), public.set_rakeeza_key(text, text),
  public.rakeeza_runs_list(), public.rakeeza_links_list(text), public.rakeeza_link_set(text, uuid, text, uuid) to authenticated;
grant execute on function public.admin_rakeeza_runtime(), public.admin_rakeeza_begin(text, uuid), public.admin_rakeeza_finish(uuid, boolean, jsonb, jsonb, jsonb, bigint),
  public.admin_rakeeza_teachers(uuid, jsonb), public.admin_rakeeza_programs(uuid, jsonb), public.admin_rakeeza_students(uuid, jsonb),
  public.admin_rakeeza_create_student(uuid, uuid, text, jsonb), public.admin_rakeeza_attendance(uuid, jsonb) to service_role;
