-- D232: مطابقة شعب «قراءة عربية» بدورات المركز القائمة (إصلاح D231 بعد أول مزامنة حقيقية، بقرار المالك 2026-12-01).
-- أسماء الدورات القائمة لا تحمل الشعبة («دورة القراءة العربية»، «… (الصف الرابع)»)، فأنشأت المزامنة 12 دورة بلا معلم.
-- (1) مفتاح الشعبة يقرأ أيضاً «(الصف X)» في آخر الاسم؛ (2) بعد الاسم: المطابقة بطلاب الشعبة (المربوطين، والمرشَّح الأول لمن في المراجعة)؛
-- (3) بلا مطابقة والمركز فيه دورة غير مربوطة ← مراجعة في «ربط الشعب» لا إنشاء؛ والإنشاء بلا معلم حين لا تبقى دورة غير مربوطة.

create or replace function private.rakeeza_section_key(p text) returns text
language sql immutable set search_path = '' as $$
  select private.norm_ar_name(
    case when coalesce(p, '') ~ '\(\s*(الصف\s+)?[^()]+\)\s*$'
         then regexp_replace(p, '^.*\(\s*(الصف\s+)?([^()]+?)\s*\)\s*$', '\2')
         else regexp_replace(coalesce(p, ''), '^.*\s[-–]\s', '') end)
$$;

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

      if v_kind = 'hifz_circle' then
        v_name := left('تحفيظ - ' || btrim(sec ->> 'name'), 120);
        if not v_found or l.sufraa_id is null then
          if not v_active then
            insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'skipped', v_data)
            on conflict (kind, rakeeza_id) do update set data = excluded.data, updated_at = now();
            continue;
          end if;
          insert into public.circles (center_id, name, type, gender, delivery_mode) values (v_center, v_name, 'hifz', 'mixed', 'in_person')
          returning id into v_circle;
          v_applied := jsonb_build_object('name', v_name);
          insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values ('section', v_rid, v_circle, 'linked', v_data || jsonb_build_object('applied', v_applied))
          on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
          n_hifz_new := n_hifz_new + 1;
        else
          v_circle := l.sufraa_id;
          update public.circles set active = v_active where id = v_circle and active is distinct from v_active;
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

      -- «قراءة عربية»: الاسم الرئيسي البرنامج والفرعي الشعبة
      v_name := left('قراءة عربية - ' || btrim(sec ->> 'name'), 120);
      if v_found and l.status = 'skipped' then
        update private.rakeeza_links set data = v_data || jsonb_build_object('applied', v_applied), updated_at = now() where kind = 'section' and rakeeza_id = v_rid;
        continue;
      end if;
      if v_found and l.status = 'create' then
        v_ids := '{}';
      elsif v_found and l.status = 'linked' then
        v_ids := array[l.sufraa_id];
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
        -- بلا مطابقة والمركز فيه دورات غير مربوطة: مراجعة لا إنشاء (D232)، فيختار المدير دورتها في «ربط الشعب»
        if exists (select 1 from public.circles c where c.center_id = v_center and c.type = 'course' and c.active
                     and not exists (select 1 from private.rakeeza_links x where x.kind = 'section' and x.sufraa_id = c.id and x.status = 'linked')) then
          insert into private.rakeeza_links (kind, rakeeza_id, status, data) values ('section', v_rid, 'review', v_data || '{"reason":"لا دورة مطابقة بالاسم أو بالطلاب"}')
          on conflict (kind, rakeeza_id) do update set status = 'review', data = excluded.data, updated_at = now();
          n_course_review := n_course_review + 1;
          continue;
        end if;
        -- بلا دورة مطابقة: دورة جديدة بلا معلم (يعيّنه المدير)
        insert into public.circles (center_id, name, type, gender, delivery_mode, program_id)
        values (v_center, v_name, 'course', 'mixed', 'in_person', v_c02) returning id into v_circle;
        v_applied := jsonb_build_object('name', v_name);
        insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data)
        values ('section', v_rid, v_circle, 'linked', v_data || jsonb_build_object('created', true, 'applied', v_applied))
        on conflict (kind, rakeeza_id) do update set sufraa_id = excluded.sufraa_id, status = 'linked', data = excluded.data, updated_at = now();
        n_course_new := n_course_new + 1;
        continue;
      end if;

      v_circle := v_ids[1];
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
        update public.circles set active = false where id = v_circle and active and coalesce((l.data ->> 'created')::boolean, (v_data ->> 'created')::boolean, false);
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
