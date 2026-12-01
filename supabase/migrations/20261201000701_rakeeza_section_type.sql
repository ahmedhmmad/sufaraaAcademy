-- spec/97: نوع شعبة الركيزة (حلقة تحفيظ أو دورة) يختاره المدير لكل شعبة أو لكل برنامج (بطلب المالك 2026-12-01؛ يعدّل D231).
--   (1) النوع المستهدف: data.target_type في رابط الشعبة، وإلا نوع البرنامج المختار (rakeeza_settings.program_types)، وإلا من برنامج الركيزة كما كان؛
--   (2) المزامنة تتفرع بالنوع المستهدف لا بالبرنامج: التحفيظ يُنشأ ويُدار (المحفّظ والأيام)، والدورة تُطابَق أو تُراجع أو تُنشأ؛
--   (3) تغيير نوع شعبة مربوطة يفكّ ربطها (تبقى القديمة كما هي)، فتُنشئها المزامنة التالية بالنوع الجديد وتنقل تسجيلات طلابها إليها؛
--   (4) الحضور يُكتب في حلقة الشعبة أيّاً كان نوعها، ويُنسخ إلى حلقة تحفيظ الطالب إن كانت غيرها؛
--   (5) «ربط الشعب» يربط بحلقة من النوع المختار، و«تخطَّ» يثبت للتحفيظ أيضاً، و«أنشئها» لا تحوّله المزامنة إلى مراجعة.

alter table private.rakeeza_settings
  add column program_types jsonb not null default '{}' check (jsonb_typeof(program_types) = 'object');

-- النوع المستهدف للشعبة من بيانات رابطها
create function private.rakeeza_section_target(p_data jsonb) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(p_data ->> 'target_type',
                  (select s.program_types ->> (p_data ->> 'program_id') from private.rakeeza_settings s where s.id),
                  case when p_data ->> 'program_kind' = 'hifz_circle' then 'hifz' else 'course' end)
$$;
revoke all on function private.rakeeza_section_target(jsonb) from public, anon, authenticated;

-- (1) تطبيق نوع على شعبة: المربوطة بغير النوع يُفكّ ربطها (التحفيظ يُنشأ تلقائياً، والدورة «أنشئها»)
create function private.rakeeza_apply_type(p_rakeeza_id uuid, p_type text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  l private.rakeeza_links;
begin
  select * into l from private.rakeeza_links where kind = 'section' and rakeeza_id = p_rakeeza_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if private.rakeeza_section_target(l.data) = p_type then
    update private.rakeeza_links set data = data || jsonb_build_object('target_type', p_type), updated_at = now()
     where kind = 'section' and rakeeza_id = p_rakeeza_id;
    return false;
  end if;
  if l.status = 'linked' then
    update private.rakeeza_links
       set status = case when p_type = 'course' then 'create' else 'review' end, sufraa_id = null, updated_at = now(),
           data = (data - 'applied' - 'created' - 'auto' - 'unlinked_circle' - 'admin_skip')
                  || jsonb_build_object('target_type', p_type, 'previous_circle', l.sufraa_id,
                                        'reason', 'غُيِّر نوعها إلى ' || case p_type when 'hifz' then 'حلقة تحفيظ' else 'دورة' end
                                                  || ': تُنشأ في المزامنة التالية، والحلقة السابقة باقية كما هي')
     where kind = 'section' and rakeeza_id = p_rakeeza_id;
  else
    update private.rakeeza_links set data = (data - 'unlinked_circle') || jsonb_build_object('target_type', p_type), updated_at = now()
     where kind = 'section' and rakeeza_id = p_rakeeza_id;
  end if;
  return true;
end
$$;
revoke all on function private.rakeeza_apply_type(uuid, text) from public, anon, authenticated;

create function private.rakeeza_section_type(p_rakeeza_id uuid, p_type text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_changed boolean;
begin
  perform private.require_settings_rakeeza();
  if p_type is null or p_type not in ('hifz', 'course') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('type')));
  end if;
  v_changed := private.rakeeza_apply_type(p_rakeeza_id, p_type);
  if v_changed then
    update private.rakeeza_settings set cursors = cursors - 'students' - 'attendance' where id;
  end if;
  perform audit.log('rakeeza_section_type', 'rakeeza_links', 'section:' || p_rakeeza_id, (select s.center_id from private.rakeeza_settings s where s.id),
    array['target_type'], jsonb_build_object('type', p_type, 'changed', v_changed));
  return jsonb_build_object('ok', true, 'changed', v_changed::int);
end
$$;

create function private.rakeeza_program_type(p_program_id uuid, p_type text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r record;
  n int := 0;
begin
  perform private.require_settings_rakeeza();
  if p_type is null or p_type not in ('hifz', 'course') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('type')));
  end if;
  if p_program_id is null or not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.data ->> 'program_id' = p_program_id::text) then
    perform private.raise_error('not_found');
  end if;
  -- الشعب الجديدة في البرنامج لاحقاً تأخذ النوع نفسه
  update private.rakeeza_settings set program_types = program_types || jsonb_build_object(p_program_id::text, p_type) where id;
  for r in select x.rakeeza_id from private.rakeeza_links x where x.kind = 'section' and x.data ->> 'program_id' = p_program_id::text order by x.rakeeza_id loop
    if private.rakeeza_apply_type(r.rakeeza_id, p_type) then n := n + 1; end if;
  end loop;
  if n > 0 then
    update private.rakeeza_settings set cursors = cursors - 'students' - 'attendance' where id;
  end if;
  perform audit.log('rakeeza_program_type', 'rakeeza_settings', 'program:' || p_program_id, (select s.center_id from private.rakeeza_settings s where s.id),
    array['program_types'], jsonb_build_object('type', p_type, 'changed', n));
  return jsonb_build_object('ok', true, 'changed', n);
end
$$;
revoke all on function private.rakeeza_section_type(uuid, text), private.rakeeza_program_type(uuid, text) from public, anon;
grant execute on function private.rakeeza_section_type(uuid, text), private.rakeeza_program_type(uuid, text) to authenticated;

create function public.rakeeza_section_type(p_rakeeza_id uuid, p_type text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.rakeeza_section_type(p_rakeeza_id, p_type) $$;
create function public.rakeeza_program_type(p_program_id uuid, p_type text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.rakeeza_program_type(p_program_id, p_type) $$;
revoke all on function public.rakeeza_section_type(uuid, text), public.rakeeza_program_type(uuid, text) from public, anon;
grant execute on function public.rakeeza_section_type(uuid, text), public.rakeeza_program_type(uuid, text) to authenticated;

-- (2) الشعب: التفرع بالنوع المستهدف
create or replace function private.admin_rakeeza_programs(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
  v_c02 uuid := (select pr.id from public.programs pr where pr.code = 'C02');
  prog jsonb;
  sec jsonb;
  l private.rakeeza_links;
  v_found boolean;
  v_kind text;
  v_type text;
  v_active boolean;
  v_data jsonb;
  v_applied jsonb;
  v_circle uuid;
  v_ids uuid[];
  v_name text;
  v_local_name text;
  v_teacher uuid;
  v_cur_teacher uuid;
  v_dec text;
  v_rid uuid;
  n_hifz_new int := 0; n_hifz_upd int := 0; n_course_auto int := 0; n_course_review int := 0; n_course_new int := 0; n_teach int := 0;
  n_sections int := 0; n_renamed int := 0; n_conf int := 0;
begin
  perform private.rakeeza_as(p_actor);
  for prog in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    v_kind := prog ->> 'kind';
    for sec in select * from jsonb_array_elements(coalesce(prog -> 'sections', '[]')) loop
      n_sections := n_sections + 1;
      v_rid := (sec ->> 'id')::uuid;
      v_active := coalesce((sec ->> 'active')::boolean, false) and not coalesce((sec ->> 'deleted')::boolean, false)
                  and not coalesce((prog ->> 'deleted')::boolean, false);
      v_data := jsonb_build_object('program_kind', v_kind, 'program_id', prog ->> 'id', 'program_name', prog ->> 'name', 'name', sec ->> 'name',
                                   'active', v_active, 'teacher_id', sec ->> 'teacher_id', 'days', sec -> 'days');
      select * into l from private.rakeeza_links where kind = 'section' and rakeeza_id = v_rid for update;
      v_found := found;
      v_applied := coalesce(case when v_found then l.data -> 'applied' end, '{}');
      -- شعبة حُذفت حلقتها (spec/96): تبقى العلامة ما دامت بلا حلقة، لتعيد الاستعادة ربطها
      if v_found and l.sufraa_id is null and l.data ? 'unlinked_circle' then
        v_data := v_data || jsonb_build_object('unlinked_circle', l.data -> 'unlinked_circle');
      end if;
      -- اختيارات المدير (spec/97): النوع، والتخطّي، وسبب فكّ الربط ما دامت بلا حلقة
      if v_found then
        v_data := v_data || jsonb_strip_nulls(jsonb_build_object('target_type', l.data -> 'target_type',
                    'admin_skip', case when l.status = 'skipped' then l.data -> 'admin_skip' end,
                    'previous_circle', case when l.sufraa_id is null then l.data -> 'previous_circle' end,
                    'reason', case when l.sufraa_id is null and l.data ? 'previous_circle' then l.data -> 'reason' end));
      end if;
      v_type := private.rakeeza_section_target(v_data);

      if v_type = 'hifz' then
        v_name := left(case when v_kind = 'hifz_circle' then 'تحفيظ' else coalesce(nullif(btrim(prog ->> 'name'), ''), 'تحفيظ') end
                       || ' - ' || btrim(sec ->> 'name'), 120);
        if v_found and l.status = 'skipped' and v_data ? 'admin_skip' then
          update private.rakeeza_links set data = v_data || jsonb_build_object('applied', v_applied), updated_at = now() where kind = 'section' and rakeeza_id = v_rid;
          continue;
        end if;
        if not v_found or l.sufraa_id is null then
          if not v_active then
            insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'skipped', v_data)
            on conflict (kind, rakeeza_id) do update set data = excluded.data, updated_at = now();
            continue;
          end if;
          -- حلقة تحفيظ نشطة بالاسم نفسه غير مربوطة (كالعائدة إلى نوعها الأول): تُربط ولا تُكرَّر
          select c.id into v_circle from public.circles c
           where c.center_id = v_center and c.type = 'hifz' and c.name = v_name and c.active and c.deleted_at is null
             and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked');
          if v_circle is null then
            if exists (select 1 from public.circles c where c.center_id = v_center and c.type = 'hifz' and c.name = v_name and c.deleted_at is null) then
              v_name := left(v_name, 110) || ' (' || left(v_rid::text, 4) || ')';
            end if;
            insert into public.circles (center_id, name, type, gender, delivery_mode) values (v_center, v_name, 'hifz', 'mixed', 'in_person')
            returning id into v_circle;
          end if;
          v_applied := jsonb_build_object('name', v_name);
          v_data := v_data - 'previous_circle' - 'reason' - 'unlinked_circle';
          insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('section', v_rid, v_circle, 'linked', v_data || jsonb_build_object('applied', v_applied))
          on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
          n_hifz_new := n_hifz_new + 1;
        else
          v_circle := l.sufraa_id;
          update public.circles set active = v_active where id = v_circle and active is distinct from v_active and deleted_at is null;
          if found then n_hifz_upd := n_hifz_upd + 1; end if;
          select c.name into v_local_name from public.circles c where c.id = v_circle;
          v_dec := private.rakeeza_decide('section', v_rid, v_circle, 'name', v_local_name, to_jsonb(v_local_name), to_jsonb(v_name), v_applied -> 'name');
          if v_dec = 'apply' then
            update public.circles set name = v_name where id = v_circle;
            n_hifz_upd := n_hifz_upd + 1;
          elsif v_dec = 'conflict' then n_conf := n_conf + 1;
          end if;
          if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object('name', v_name); end if;
        end if;
        if v_active then
          perform private.rakeeza_set_days(v_circle, sec -> 'days');
          v_teacher := (select t.sufraa_id from private.rakeeza_links t where t.kind = 'teacher' and t.rakeeza_id = nullif(sec ->> 'teacher_id', '')::uuid and t.status = 'linked');
          v_cur_teacher := (select t.user_id from public.circle_teachers t where t.circle_id = v_circle and t.kind = 'main' and t.valid_to is null limit 1);
          v_dec := private.rakeeza_decide('section', v_rid, v_circle, 'teacher', v_name, to_jsonb(v_cur_teacher), to_jsonb(v_teacher), v_applied -> 'teacher');
          if v_dec = 'apply' then
            if private.rakeeza_main_teacher(v_circle, v_teacher) then n_teach := n_teach + 1; end if;
          elsif v_dec = 'conflict' then n_conf := n_conf + 1;
          end if;
          if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object('teacher', v_teacher); end if;
        end if;
        update private.rakeeza_links set data = v_data || jsonb_build_object('applied', v_applied), updated_at = now()
         where kind = 'section' and rakeeza_id = v_rid;
        continue;
      end if;

      -- دورة: «قراءة عربية - الشعبة» لشعب القراءة، و«<البرنامج> - الشعبة» لشعب برنامج التحفيظ
      v_name := left(case when v_kind = 'hifz_circle' then coalesce(nullif(btrim(prog ->> 'name'), ''), 'تحفيظ القرآن الكريم') else 'قراءة عربية' end
                     || ' - ' || btrim(sec ->> 'name'), 120);
      if v_found and l.status = 'skipped' then
        update private.rakeeza_links set data = v_data || jsonb_build_object('applied', v_applied), updated_at = now() where kind = 'section' and rakeeza_id = v_rid;
        continue;
      end if;
      if v_found and l.status = 'create' then
        v_ids := '{}';
      elsif v_found and l.status = 'linked' then
        v_ids := array[l.sufraa_id];
      elsif v_kind = 'hifz_circle' then
        -- شعبة تحفيظ اختيرت دورةً: لا مطابقة بأسماء دورات القراءة ولا بطلابها (تُنشأ)
        v_ids := '{}';
      else
        -- آلياً: اسم الشعبة = ما بعد «-» في اسم الدورة؛ وإلا الصف وحده إن كانت شعبته الوحيدة («الرابع» ← «الرابع أ»)
        select array_agg(c.id) into v_ids from public.circles c
         where c.center_id = v_center and c.type = 'course' and c.active
           and private.rakeeza_section_key(c.name) = private.rakeeza_section_key(sec ->> 'name')
           and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked');
        -- بطلاب الشعبة (D232): الدورة القائمة التي فيها أكثر طلابها المربوطين أو مرشَّحيهم الأوائل، إن انفردت بالأكثر
        if coalesce(cardinality(v_ids), 0) = 0 then
          with votes as (
            select e.circle_id, count(*) as n
              from private.rakeeza_links sl
              join public.enrollments e on e.status = 'active'
                and e.student_id = case when sl.status = 'linked' then sl.sufraa_id
                                        else (sl.data -> 'candidates' -> 0 ->> 'student_id')::uuid end
              join public.circles c on c.id = e.circle_id and c.center_id = v_center and c.type = 'course' and c.active
             where sl.kind = 'student' and sl.status in ('linked', 'review')
               and sl.data -> 'sections' ? (sec ->> 'name')
               and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked')
             group by e.circle_id
          ), ranked as (select circle_id, n, rank() over (order by n desc) as r from votes)
          select case when count(*) = 1 then array_agg(circle_id) end into v_ids from ranked where r = 1;
        end if;
        if coalesce(cardinality(v_ids), 0) = 0
           and (select count(*) from jsonb_array_elements(prog -> 'sections') o
                 where regexp_replace(private.norm_ar_name(o ->> 'name'), ' [^ ]$', '') = regexp_replace(private.norm_ar_name(sec ->> 'name'), ' [^ ]$', '')) = 1 then
          select array_agg(c.id) into v_ids from public.circles c
           where c.center_id = v_center and c.type = 'course' and c.active
             and private.rakeeza_section_key(c.name) = regexp_replace(private.norm_ar_name(sec ->> 'name'), ' [^ ]$', '')
             and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked');
        end if;
      end if;

      if coalesce(cardinality(v_ids), 0) > 1 then
        insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'review', v_data)
        on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
        n_course_review := n_course_review + 1;
        continue;
      end if;

      if coalesce(cardinality(v_ids), 0) = 0 then
        if not v_active then
          insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'skipped', v_data)
          on conflict (kind, rakeeza_id) do update set status = 'skipped', data = excluded.data, updated_at = now();
          continue;
        end if;
        -- بلا مطابقة والمركز فيه دورات غير مربوطة: مراجعة لا إنشاء (D232)، إلا إن قرر المدير «أنشئها» أو كانت شعبة تحفيظ اختيرت دورةً
        if not (v_found and l.status = 'create') and v_kind is distinct from 'hifz_circle'
           and exists (select 1 from public.circles c where c.center_id = v_center and c.type = 'course' and c.active
                         and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked')) then
          insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'review', v_data || jsonb_build_object('reason', coalesce(v_data ->> 'reason', 'لا دورة مطابقة بالاسم أو بالطلاب')))
          on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
          n_course_review := n_course_review + 1;
          continue;
        end if;
        -- بلا دورة مطابقة: دورة جديدة بلا معلم (يعيّنه المدير)؛ وبرنامجها C02 لشعب القراءة، وبلا برنامج لغيرها
        insert into public.circles (center_id, name, type, gender, delivery_mode, program_id)
        values (v_center, v_name, 'course', 'mixed', 'in_person', case when v_kind = 'hifz_circle' then null else v_c02 end) returning id into v_circle;
        v_applied := jsonb_build_object('name', v_name);
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data)
        values ('section', v_rid, v_circle, 'linked', (v_data - 'previous_circle' - 'reason' - 'unlinked_circle') || jsonb_build_object('created', true, 'applied', v_applied))
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
        n_course_new := n_course_new + 1;
        continue;
      end if;

      v_circle := v_ids[1];
      v_data := v_data - 'previous_circle' - 'reason';
      if not (v_found and l.status = 'linked') then
        n_course_auto := n_course_auto + 1;
        v_data := v_data || '{"auto":"name"}';
      elsif l.data ? 'created' then
        v_data := v_data || '{"created":true}';
      end if;
      select c.name into v_local_name from public.circles c where c.id = v_circle;
      -- أول ربط: إعادة التسمية بقرار المالك؛ بعده بقاعدة التعارض
      v_dec := case when v_applied -> 'name' is null then case when v_local_name = v_name then 'same' else 'apply' end
                    else private.rakeeza_decide('section', v_rid, v_circle, 'name', v_local_name, to_jsonb(v_local_name), to_jsonb(v_name), v_applied -> 'name') end;
      if v_dec = 'apply' then
        update public.circles set name = v_name where id = v_circle;
        n_renamed := n_renamed + 1;
      elsif v_dec = 'conflict' then n_conf := n_conf + 1;
      end if;
      if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object('name', v_name); end if;
      if not v_active then
        update public.circles set active = false where id = v_circle and active and deleted_at is null and coalesce((l.data ->> 'created')::boolean, (v_data ->> 'created')::boolean, false);
      end if;
      insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('section', v_rid, v_circle, 'linked', v_data || jsonb_build_object('applied', v_applied))
      on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
    end loop;
  end loop;
  return jsonb_build_object('sections', n_sections, 'hifz_created', n_hifz_new, 'hifz_updated', n_hifz_upd, 'courses_linked', n_course_auto,
                            'courses_created', n_course_new, 'courses_review', n_course_review, 'courses_renamed', n_renamed,
                            'teachers_assigned', n_teach, 'conflicts', n_conf);
end
$$;

-- (4) الحضور: في حلقة الشعبة أيّاً كان نوعها، ونسخة في حلقة تحفيظ الطالب إن كانت غيرها
create or replace function private.admin_rakeeza_attendance(p_actor uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  it jsonb;
  v_rid uuid;
  v_student uuid;
  v_name text;
  v_course uuid;
  v_hifz uuid;
  v_date date;
  v_remote jsonb;
  v_local jsonb;
  v_link private.rakeeza_links;
  v_dec text;
  v_res text;
  t record;
  n_seen int := 0; n_written int := 0; n_deleted int := 0; n_unlinked int := 0; n_same int := 0; n_conf int := 0; n_hifz int := 0;
begin
  perform private.rakeeza_as(p_actor);
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    n_seen := n_seen + 1;
    v_rid := (it ->> 'id')::uuid;
    v_date := (it ->> 'date')::date;
    v_student := (select x.sufraa_id from private.rakeeza_links x where x.kind = 'student' and x.rakeeza_id = (it ->> 'student_id')::uuid and x.status = 'linked');
    v_course := (select x.sufraa_id from private.rakeeza_links x join public.circles c on c.id = x.sufraa_id and c.deleted_at is null
                  where x.kind = 'section' and x.rakeeza_id = (it ->> 'section_id')::uuid and x.status = 'linked');
    if v_student is null or v_course is null then
      n_unlinked := n_unlinked + 1;
      continue;
    end if;
    -- حلقة التحفيظ (المربوطة بالركيزة) التي كان الطالب مسجَّلاً فيها ذلك اليوم، إن كانت غير حلقة الشعبة
    v_hifz := (select e.circle_id from public.enrollments e
                 join public.circles c on c.id = e.circle_id and c.type = 'hifz' and c.deleted_at is null
                 join private.rakeeza_links x on x.kind = 'section' and x.sufraa_id = e.circle_id and x.status = 'linked'
                where e.student_id = v_student and e.circle_id <> v_course
                  and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)
                order by e.start_date desc limit 1);
    v_name := (select p.full_name from public.students s join public.profiles p on p.id = s.profile_id where s.id = v_student);
    v_remote := case when coalesce((it ->> 'deleted')::boolean, false) then '"deleted"'::jsonb
                     else jsonb_build_object('status', case when it ->> 'status' = 'absent' then 'absent' else 'present' end,
                                             'note', left(nullif(concat_ws(' ', case it ->> 'status' when 'late' then '(الركيزة: متأخر)' when 'excused' then '(الركيزة: بعذر)' end,
                                                                           nullif(btrim(it ->> 'note'), '')), ''), 500)) end;
    for t in select * from (values ('attendance', v_course), ('attendance_hifz', v_hifz)) as x(kind, circle) where x.circle is not null loop
      select * into v_link from private.rakeeza_links where kind = t.kind and rakeeza_id = v_rid;
      if not found then v_link := null; end if;
      v_local := (select jsonb_build_object('status', a.status, 'note', a.note) from public.student_attendance a
                   where a.student_id = v_student and a.circle_id = t.circle and a.work_date = v_date);
      -- لا سجل هنا والقادم «محذوف»: متطابقان. وما طُبِّق في حلقة أخرى (قبل تغيير النوع أو الحذف) لا يُحسب هنا
      v_dec := case when v_local is null and v_remote = '"deleted"'::jsonb then 'same'
                    else private.rakeeza_decide(t.kind, v_rid, v_student, 'attendance',
                           v_name || ' · ' || v_date::text || ' · ' || (select c.name from public.circles c where c.id = t.circle),
                           v_local, v_remote, case when v_link.data ->> 'circle_id' = t.circle::text then v_link.data -> 'applied' -> 'attendance' end,
                           jsonb_build_object('student_id', v_student, 'circle_id', t.circle, 'date', v_date)) end;
      if v_dec = 'apply' then
        v_res := private.rakeeza_write_attendance(v_student, t.circle, v_date, v_remote, p_actor);
        if v_res = 'deleted' then n_deleted := n_deleted + 1; elsif v_res = 'written' then n_written := n_written + 1; end if;
        if t.kind = 'attendance_hifz' then n_hifz := n_hifz + 1; end if;
      elsif v_dec = 'conflict' then
        n_conf := n_conf + 1;
      else
        n_same := n_same + 1;
      end if;
      if v_dec in ('apply', 'same') then
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data)
        values (t.kind, v_rid, v_student, 'linked', jsonb_build_object('circle_id', t.circle, 'date', v_date, 'applied', jsonb_build_object('attendance', v_remote)))
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
      end if;
    end loop;
  end loop;
  return jsonb_build_object('attendance', n_seen, 'attendance_written', n_written, 'attendance_unchanged', n_same,
                            'attendance_deleted', n_deleted, 'attendance_unlinked', n_unlinked, 'attendance_hifz', n_hifz, 'conflicts', n_conf);
end
$$;

-- (5) قائمة الربط: النوع المستهدف لكل شعبة، وحلقات التحفيظ والدورات النشطة للاختيار
create or replace function private.rakeeza_links_list(p_kind text) returns jsonb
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
                 'target_type', case when l.kind = 'section' then private.rakeeza_section_target(l.data) end,
                 'sufraa_name', case l.kind
                    when 'section' then (select c.name from public.circles c where c.id = l.sufraa_id)
                    when 'teacher' then (select p.full_name from public.profiles p where p.id = l.sufraa_id)
                    when 'student' then (select p.full_name from public.students st join public.profiles p on p.id = st.profile_id where st.id = l.sufraa_id) end)
               order by (l.status = 'review') desc, l.data ->> 'program_kind', l.data ->> 'name', l.data ->> 'full_name')
             from private.rakeeza_links l
            where l.kind = p_kind and (p_kind <> 'student' or l.status in ('review', 'create', 'skipped'))), '[]'::jsonb),
    'options', case p_kind
      when 'section' then coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type) order by c.name)
                                      from public.circles c where c.center_id = v_center and c.type in ('course', 'hifz') and c.active and c.deleted_at is null), '[]'::jsonb)
      when 'teacher' then coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name)
                                      from public.profiles p where p.account_kind = 'staff' and p.active and p.archived_at is null), '[]'::jsonb)
      else '[]'::jsonb end);
end
$$;

-- قرار المدير في صف ربط: الشعبة تُربط بحلقة من نوعها المستهدف (التحفيظ لم يعد «يُدار» بلا خيارات)
create or replace function private.rakeeza_link_set(p_kind text, p_rakeeza_id uuid, p_action text, p_target uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  l private.rakeeza_links;
  v_center uuid := (select s.center_id from private.rakeeza_settings s where s.id);
begin
  perform private.require_settings_rakeeza();
  select * into l from private.rakeeza_links where kind = p_kind and rakeeza_id = p_rakeeza_id for update;
  if not found or p_kind not in ('teacher', 'section', 'student') then perform private.raise_error('not_found'); end if;
  if p_action = 'link' then
    if p_target is null
       or (p_kind = 'section' and not exists (select 1 from public.circles c where c.id = p_target and c.center_id = v_center and c.deleted_at is null
                                                and c.type = private.rakeeza_section_target(l.data)))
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
    update private.rakeeza_links set status = 'linked', sufraa_id = p_target, updated_at = now(),
           data = case when p_kind = 'section' then data - 'admin_skip' - 'previous_circle' - 'reason' - 'unlinked_circle' else data end
     where kind = p_kind and rakeeza_id = p_rakeeza_id;
  elsif p_action = 'create' and p_kind in ('student', 'section') then
    update private.rakeeza_links set status = 'create', sufraa_id = null, updated_at = now(), data = data - 'admin_skip' where kind = p_kind and rakeeza_id = p_rakeeza_id;
  elsif p_action = 'skip' then
    update private.rakeeza_links set status = 'skipped', sufraa_id = null, updated_at = now(),
           data = case when p_kind = 'section' then data || '{"admin_skip":true}' else data end
     where kind = p_kind and rakeeza_id = p_rakeeza_id;
  elsif p_action = 'review' then
    update private.rakeeza_links set status = 'review', sufraa_id = null, updated_at = now(), data = data - 'admin_skip' where kind = p_kind and rakeeza_id = p_rakeeza_id;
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
