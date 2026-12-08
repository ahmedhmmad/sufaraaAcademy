-- spec/109 (بطلب المالك 2026-12-08): خيارات مزامنة الركيزة.
--   (1) أجزاء المزامنة تُختار لكل تشغيل يدوي، وللمجدولة أجزاء محفوظة: structure (المحفّظون والشعب)، students_new (الجدد)،
--       enrollments (التسجيل والنقل والفصل)، profile (البيانات الشخصية)، attendance (الحضور والغياب).
--   (2) سياسة لكل حقل شخصي: off (لا يُحدَّث)، empty (يملأ الفارغ فقط)، default (ما لم يُعدَّل في سفراء: القاعدة الحالية)، always (الركيزة دائماً).
--       الهوية المسجَّلة لطالب آخر تبقى تعارضاً في كل السياسات.

alter table private.rakeeza_settings
  add column schedule_parts jsonb not null default '{"structure":true,"students_new":true,"enrollments":true,"profile":true,"attendance":true}'
    check (jsonb_typeof(schedule_parts) = 'object'),
  add column field_policies jsonb not null default '{}' check (jsonb_typeof(field_policies) = 'object'),
  add column run_parts jsonb;
alter table private.rakeeza_runs add column parts jsonb;

-- الأجزاء مكتملة: كل مفتاح معروف قيمته منطقية، والناقص يُعدّ مفعَّلاً
create function private.rakeeza_parts_norm(p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_object_agg(k, coalesce((p ->> k)::boolean, true))
    from unnest(array['structure', 'students_new', 'enrollments', 'profile', 'attendance']) k
$$;

-- هل الجزء مفعَّل في التشغيل الجاري؟ (بلا تشغيل جارٍ: مفعَّل، كما في الاختبارات والاستدعاء المباشر)
create function private.rakeeza_part(p_part text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select (s.run_parts ->> p_part)::boolean from private.rakeeza_settings s where s.id), true)
$$;

create function private.rakeeza_field_policy(p_field text) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select s.field_policies ->> p_field from private.rakeeza_settings s where s.id), 'default')
$$;

-- قرار حقل شخصي للطالب بسياسته. 'skip' = لا يُمسّ (والقيمة المطبَّقة لا تتغير)
create function private.rakeeza_student_decide(p_rid uuid, p_sid uuid, p_field text, p_subject text,
                                               p_local jsonb, p_remote jsonb, p_applied jsonb, p_target jsonb default '{}', p_reason text default null)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_pol text := private.rakeeza_field_policy(p_field);
  v_local jsonb := case when p_local = 'null'::jsonb then null else p_local end;
  v_remote jsonb := case when p_remote = 'null'::jsonb then null else p_remote end;
begin
  if not private.rakeeza_part('profile') or v_pol = 'off' then return 'skip'; end if;
  -- السبب المانع (هوية لطالب آخر) يبقى تعارضاً بالقاعدة الحالية أياً كانت السياسة
  if v_pol = 'default' or p_reason is not null then
    return private.rakeeza_decide('student', p_rid, p_sid, p_field, p_subject, p_local, p_remote, p_applied, p_target, p_reason);
  end if;
  if v_remote is null then return 'keep'; end if;
  if v_local is not distinct from v_remote then
    delete from private.rakeeza_conflicts where kind = 'student' and rakeeza_id = p_rid and field = p_field and status = 'open';
    return 'same';
  end if;
  if v_pol = 'empty' then
    if v_local is null then
      delete from private.rakeeza_conflicts where kind = 'student' and rakeeza_id = p_rid and field = p_field and status = 'open';
      return 'apply';
    end if;
    return 'keep';
  end if;
  -- always
  update private.rakeeza_conflicts set status = 'took_remote', resolved_at = now(), updated_at = now()
   where kind = 'student' and rakeeza_id = p_rid and field = p_field and status = 'open';
  return 'apply';
end
$$;

revoke all on function private.rakeeza_parts_norm(jsonb), private.rakeeza_part(text), private.rakeeza_field_policy(text),
  private.rakeeza_student_decide(uuid, uuid, text, text, jsonb, jsonb, jsonb, jsonb, text) from public, anon, authenticated;

-- الطالب: الحقول بسياستها، والتسجيل بجزئه. استبدال في نص الدالة القائم
do $patch$
declare
  v_def text;
  v_n int;
  v_anchor constant text := E'  -- الحلقات التي يبقى فيها الطالب نشطاً حسب الركيزة\n';
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'rakeeza_apply_student' and n.nspname = 'private';
  if v_def is null then raise exception 'spec/109: private.rakeeza_apply_student غير موجودة'; end if;

  select count(*) into v_n from regexp_matches(v_def, 'private\.rakeeza_decide\(''student'', ', 'g');
  if v_n <> 1 then raise exception 'spec/109: موضع rakeeza_decide % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, 'private.rakeeza_decide(''student'', ', 'private.rakeeza_student_decide(');

  if position(v_anchor in v_def) = 0 then raise exception 'spec/109: موضع التسجيلات غير موجود'; end if;
  v_def := replace(v_def, v_anchor,
    E'  -- spec/109: جزء التسجيل مطفأ: لا تسجيل ولا نقل ولا فصل ولا تغيير حالة\n'
    || E'  if not private.rakeeza_part(''enrollments'') then\n'
    || E'    return jsonb_build_object(''enrolled'', 0, ''ended'', 0, ''profile'', n_profile, ''conflicts'', n_conflicts, ''warnings'', v_warn);\n'
    || E'  end if;\n\n' || v_anchor);
  execute v_def;
end
$patch$;

-- بدء التشغيل بأجزائه: اليدوي بما اختير (وإلا الكل)، والمجدول بأجزائه المحفوظة
drop function public.admin_rakeeza_begin(text, uuid, boolean);
drop function private.admin_rakeeza_begin(text, uuid, boolean);
create function private.admin_rakeeza_begin(p_trigger text, p_by uuid, p_full boolean default false, p_parts jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s private.rakeeza_settings;
  v_run uuid;
  v_actor uuid;
  v_cursors jsonb;
  v_parts jsonb;
begin
  select * into s from private.rakeeza_settings where id for update;
  if s.key_enc is null or s.base_url is null or s.anon_key is null or s.center_id is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_incomplete'));
  end if;
  if p_trigger = 'timer' and not s.enabled then
    return jsonb_build_object('skipped', 'disabled');
  end if;
  if p_trigger = 'timer' and s.last_scheduled_at is not null
     and s.last_scheduled_at >= private.rakeeza_last_due(s.schedule_freq, s.schedule_hour, s.schedule_dow, s.schedule_dom, now()) then
    return jsonb_build_object('skipped', 'not_due');
  end if;
  if s.running_since is not null and s.running_since > now() - interval '30 minutes' then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'rakeeza_already_running'));
  end if;
  v_actor := coalesce(p_by, s.key_set_by);
  if v_actor is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rakeeza_no_actor')); end if;
  v_parts := private.rakeeza_parts_norm(case when p_trigger = 'timer' then s.schedule_parts else coalesce(p_parts, '{}') end);
  if not exists (select 1 from jsonb_each(v_parts) x where x.value = 'true'::jsonb) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('parts')));
  end if;
  update private.rakeeza_runs set status = 'failed', finished_at = now(), errors = errors || '["انقطع التشغيل قبل اكتماله"]'::jsonb
   where status = 'running';
  insert into private.rakeeza_runs (trigger, started_by, full_sync, parts) values (p_trigger, p_by, coalesce(p_full, false), v_parts) returning id into v_run;
  update private.rakeeza_settings set running_run = v_run, running_since = now(), run_parts = v_parts,
    last_scheduled_at = case when p_trigger = 'timer' then now() else last_scheduled_at end
   where id;
  v_cursors := case when coalesce(p_full, false) then (s.cursors - 'students' - 'attendance') || jsonb_build_object('full', true) else s.cursors end;
  return jsonb_build_object('run_id', v_run, 'actor', v_actor, 'center_id', s.center_id, 'cursors', v_cursors, 'last_seq', s.last_seq,
                            'full', coalesce(p_full, false), 'parts', v_parts);
end
$$;
create function public.admin_rakeeza_begin(p_trigger text, p_by uuid default null, p_full boolean default false, p_parts jsonb default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_rakeeza_begin(p_trigger, p_by, p_full, p_parts) $$;
revoke all on function private.admin_rakeeza_begin(text, uuid, boolean, jsonb), public.admin_rakeeza_begin(text, uuid, boolean, jsonb)
  from public, anon, authenticated;
grant execute on function private.admin_rakeeza_begin(text, uuid, boolean, jsonb), public.admin_rakeeza_begin(text, uuid, boolean, jsonb) to service_role;

-- نهاية التشغيل تمسح أجزاءه (فالاستدعاء المباشر بعدها يعمل بالكل). إضافة في نص الدالة القائم
do $patch$
declare
  v_def text;
  v_n int;
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'admin_rakeeza_finish' and n.nspname = 'private';
  if v_def is null then raise exception 'spec/109: private.admin_rakeeza_finish غير موجودة'; end if;
  select count(*) into v_n from regexp_matches(v_def, 'running_run = null', 'g');
  if v_n <> 1 then raise exception 'spec/109: موضع running_run في finish % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, 'running_run = null', 'running_run = null, run_parts = null');
  execute v_def;
end
$patch$;

-- الضبط: أجزاء المجدولة وسياسات الحقول (settings.rakeeza، مدقَّق)
create function private.set_rakeeza_sync_options(p_schedule_parts jsonb, p_field_policies jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_parts jsonb;
  v_pol jsonb;
  v_old private.rakeeza_settings;
begin
  perform private.require_settings_rakeeza();
  if p_schedule_parts is null or jsonb_typeof(p_schedule_parts) <> 'object' or p_field_policies is null or jsonb_typeof(p_field_policies) <> 'object' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('options')));
  end if;
  v_parts := private.rakeeza_parts_norm(p_schedule_parts);
  if not exists (select 1 from jsonb_each(v_parts) x where x.value = 'true'::jsonb) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('parts')));
  end if;
  if exists (select 1 from jsonb_each_text(p_field_policies) x
              where x.key not in ('full_name', 'birth_date', 'gender', 'whatsapp', 'guardian_phone', 'national_id')
                 or x.value not in ('off', 'empty', 'default', 'always')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('field_policies')));
  end if;
  select jsonb_object_agg(key, value) into v_pol from jsonb_each(p_field_policies) where value <> '"default"'::jsonb;
  select * into v_old from private.rakeeza_settings where id;
  update private.rakeeza_settings set schedule_parts = v_parts, field_policies = coalesce(v_pol, '{}'), updated_at = now(), updated_by = (select auth.uid())
   where id;
  perform audit.log('rakeeza_sync_options', 'rakeeza_settings', 'options', v_old.center_id, array['schedule_parts', 'field_policies'],
    jsonb_build_object('before', jsonb_build_object('schedule_parts', v_old.schedule_parts, 'field_policies', v_old.field_policies),
                       'after', jsonb_build_object('schedule_parts', v_parts, 'field_policies', coalesce(v_pol, '{}'))));
  return jsonb_build_object('schedule_parts', v_parts, 'field_policies', coalesce(v_pol, '{}'));
end
$$;
create function private.rakeeza_sync_options() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  return (select jsonb_build_object('schedule_parts', private.rakeeza_parts_norm(s.schedule_parts), 'field_policies', s.field_policies)
            from private.rakeeza_settings s where s.id);
end
$$;
create function public.set_rakeeza_sync_options(p_schedule_parts jsonb, p_field_policies jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_rakeeza_sync_options(p_schedule_parts, p_field_policies) $$;
create function public.rakeeza_sync_options() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rakeeza_sync_options() $$;
revoke all on function private.set_rakeeza_sync_options(jsonb, jsonb), private.rakeeza_sync_options(),
  public.set_rakeeza_sync_options(jsonb, jsonb), public.rakeeza_sync_options() from public, anon;
grant execute on function private.set_rakeeza_sync_options(jsonb, jsonb), private.rakeeza_sync_options(),
  public.set_rakeeza_sync_options(jsonb, jsonb), public.rakeeza_sync_options() to authenticated;

-- سجل التشغيلات يذكر أجزاء كل تشغيل
create or replace function private.rakeeza_runs_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_sync_rakeeza();
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'trigger', r.trigger, 'full', r.full_sync, 'started_at', r.started_at, 'finished_at', r.finished_at,
            'status', r.status, 'counts', r.counts, 'errors', r.errors, 'parts', r.parts,
            'started_by', (select p.full_name from public.profiles p where p.id = r.started_by)) order by r.started_at desc)
          from (select * from private.rakeeza_runs order by started_at desc limit 20) r), '[]'::jsonb);
end
$$;
