-- spec/99 المرحلة ج (بطلب المالك 2026-12-01): البرنامج الفرعي لكل شعبة في إعدادات الركيزة، بجانب نوعها (D236).
--   التحفيظ: رمز من برامج التحفيظ (تحفيظ، قراءة عربية، تثبيت…) يصير البرنامج الافتراضي لحلقتها (D240)، فيأخذه طلابها الجدد بالمزامنة.
--   الدورة: دورة من الكتالوج تُنشأ بها دورة الشعبة حين تنشئها المزامنة (بدل C02 الثابتة).
-- يُحفظ في rakeeza_settings.section_programs ({rakeeza_id: القيمة}) لأن المزامنة تعيد بناء بيانات رابط الشعبة في كل تشغيل.
-- ولا يغيّر برامج الطلاب الحاليين (لذلك التغيير الجماعي، المرحلة د).

alter table private.rakeeza_settings
  add column section_programs jsonb not null default '{}' check (jsonb_typeof(section_programs) = 'object');

-- رمز برنامج التحفيظ المختار لشعبة (إن كان صالحاً)
create function private.rakeeza_section_hifz_program(p_rakeeza_id uuid) returns text
language sql stable security definer set search_path = '' as $$
  select h.code from public.hifz_programs h
   where h.code = (select s.section_programs ->> p_rakeeza_id::text from private.rakeeza_settings s where s.id)
     and h.active and h.course_program_id is null
$$;

-- دورة الكتالوج المختارة لشعبة (إن كانت صالحة)
create function private.rakeeza_section_course_program(p_rakeeza_id uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select pr.id from public.programs pr
   where pr.id::text = (select s.section_programs ->> p_rakeeza_id::text from private.rakeeza_settings s where s.id)
     and pr.type = 'course'
$$;

-- حلقة التحفيظ المربوطة تأخذ برنامج شعبتها افتراضياً عند كل ربط أو مزامنة
create function private.rakeeza_section_default_program() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_code text;
begin
  if new.kind <> 'section' or new.status <> 'linked' or new.sufraa_id is null then return new; end if;
  v_code := private.rakeeza_section_hifz_program(new.rakeeza_id);
  if v_code is null then return new; end if;
  update public.circles c set default_program = v_code
   where c.id = new.sufraa_id and c.type = 'hifz' and v_code = any (c.programs) and c.default_program is distinct from v_code;
  return new;
end
$$;
create trigger trg_rakeeza_section_default_program after insert or update of status, sufraa_id, data on private.rakeeza_links
  for each row execute function private.rakeeza_section_default_program();

-- اختيار البرنامج لشعبة أو أكثر (كلها من نوع واحد). null يزيل الاختيار
create function private.rakeeza_section_program(p_rakeeza_ids uuid[], p_program text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_types text[];
  v_type text;
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
  v_rid uuid;
  n int := 0;
begin
  perform private.require_settings_rakeeza();
  p_program := nullif(btrim(p_program), '');
  if coalesce(cardinality(p_rakeeza_ids), 0) = 0 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('sections')));
  end if;
  select array_agg(distinct private.rakeeza_section_target(l.data)), count(*) into v_types, n
    from private.rakeeza_links l where l.kind = 'section' and l.rakeeza_id = any (p_rakeeza_ids);
  if n <> cardinality(p_rakeeza_ids) then perform private.raise_error('not_found'); end if;
  if cardinality(v_types) <> 1 then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'sections_mixed_types'));
  end if;
  v_type := v_types[1];
  if p_program is not null then
    if v_type = 'hifz' and not exists (select 1 from public.hifz_programs h where h.code = p_program and h.active and h.course_program_id is null) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
    end if;
    if v_type = 'course' and not exists (select 1 from public.programs pr where pr.id::text = p_program and pr.type = 'course' and pr.active) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
    end if;
  end if;

  foreach v_rid in array p_rakeeza_ids loop
    update private.rakeeza_settings
       set section_programs = case when p_program is null then section_programs - v_rid::text
                                   else section_programs || jsonb_build_object(v_rid::text, p_program) end
     where id;
  end loop;
  -- حلقات التحفيظ المربوطة الآن تأخذه فوراً (ولا يُغيَّر برنامج طالب قائم)
  if v_type = 'hifz' then
    update public.circles c set default_program = p_program
      from private.rakeeza_links l
     where l.kind = 'section' and l.status = 'linked' and l.rakeeza_id = any (p_rakeeza_ids) and c.id = l.sufraa_id
       and c.type = 'hifz' and (p_program is null or p_program = any (c.programs));
  end if;
  perform audit.log('rakeeza_section_program', 'rakeeza_settings', 'sections:' || cardinality(p_rakeeza_ids), v_center,
    array['section_programs'], jsonb_build_object('type', v_type, 'program', p_program, 'sections', to_jsonb(p_rakeeza_ids)));
  return jsonb_build_object('ok', true, 'changed', n);
end
$$;

create function private.rakeeza_section_programs() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_settings_rakeeza();
  return jsonb_build_object(
    'map', (select s.section_programs from private.rakeeza_settings s where s.id),
    'courses', coalesce((select jsonb_agg(jsonb_build_object('id', pr.id, 'name', concat_ws(' ', pr.code, pr.name)) order by pr.name)
                           from public.programs pr where pr.type = 'course' and pr.active), '[]'));
end
$$;

create function public.rakeeza_section_program(p_rakeeza_ids uuid[], p_program text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.rakeeza_section_program(p_rakeeza_ids, p_program) $$;
create function public.rakeeza_section_programs() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rakeeza_section_programs() $$;

revoke all on function private.rakeeza_section_hifz_program(uuid), private.rakeeza_section_course_program(uuid), private.rakeeza_section_default_program()
  from public, anon, authenticated;
revoke all on function private.rakeeza_section_program(uuid[], text), private.rakeeza_section_programs(),
  public.rakeeza_section_program(uuid[], text), public.rakeeza_section_programs() from public, anon;
grant execute on function private.rakeeza_section_program(uuid[], text), private.rakeeza_section_programs(),
  public.rakeeza_section_program(uuid[], text), public.rakeeza_section_programs() to authenticated;

-- الدورة التي تنشئها المزامنة لشعبة تأخذ دورة الكتالوج المختارة لها. استبدال في نص الدالة القائم
do $patch$
declare
  v_def text;
  v_n int;
  v_old constant text := 'case when v_kind = ''hifz_circle'' then null else v_c02 end';
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'admin_rakeeza_programs' and n.nspname = 'private';
  if v_def is null then raise exception 'spec/99 ج: private.admin_rakeeza_programs غير موجودة'; end if;
  select count(*) into v_n from regexp_matches(v_def, 'case when v_kind = ''hifz_circle'' then null else v_c02 end', 'g');
  if v_n <> 1 then raise exception 'spec/99 ج: موضع برنامج الدورة % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, v_old, 'coalesce(private.rakeeza_section_course_program(v_rid), ' || v_old || ')');
  execute v_def;
end
$patch$;
