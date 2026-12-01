-- spec/96: المزامنة مع الركيزة والحلقة المحذوفة (إصلاح بعد D233/D234، بقرار المالك 2026-12-01: «تُنشئها من جديد»).
-- الخلل (2026-12-01): حذف المدير 29 حلقة ودورة أنشأتها المزامنة، فبقيت روابط شعبها «مربوطة»، فحاولت المزامنة إعادة تفعيلها
-- فرفضها القيد circles_deleted_is_archived وفشلت خطوة الشعب كلها، وفشل تسجيل طلاب تلك الشعب (invalid_state).
-- الإصلاح:
--   (1) الحذف الناعم يفكّ ربط شعبة الركيزة (review بلا حلقة، وعلامة unlinked_circle)، فتعاملها المزامنة التالية كشعبة جديدة:
--       التحفيظ يُنشئ حلقة جديدة، والقراءة العربية تُطابَق أو تُنشأ أو تذهب للمراجعة؛ والاستعادة تعيد الربط ما لم تُربط الشعبة بغيرها؛
--   (2) المزامنة لا تفعّل حلقة محذوفة ولا توقفها أبداً؛
--   (3) الطالب الذي شعبته النشطة تنتظر قرار المدير (review/create) لا يُعلَّم «غادر»؛
--   (4) فكّ الروابط القائمة إلى حلقات محذوفة؛
--   (5) تفرّد اسم حلقة التحفيظ في المركز بين غير المحذوفة فقط (لتُنشأ الجديدة باسم المحذوفة)، والاستعادة تُرفض إن أُخذ الاسم.

drop index public.circles_hifz_name_key;
create unique index circles_hifz_name_key on public.circles (center_id, name) where type = 'hifz' and deleted_at is null;

-- (1) الحذف الناعم والاستعادة (تغليف بإعادة التسمية كما في D166؛ والدوال الجماعية D234 تستدعي الاسم نفسه)
alter function private.soft_delete_circle(uuid, text) rename to soft_delete_circle_d233;
alter function private.restore_deleted_circle(uuid) rename to restore_deleted_circle_d233;
revoke all on function private.soft_delete_circle_d233(uuid, text), private.restore_deleted_circle_d233(uuid) from public, anon, authenticated;

create function private.rakeeza_unlink_circle(p_circle uuid) returns void
language sql security definer set search_path = '' as $$
  update private.rakeeza_links
     set status = 'review', sufraa_id = null, updated_at = now(),
         data = (data - 'applied' - 'created' - 'auto') || jsonb_build_object('unlinked_circle', p_circle, 'reason', 'حُذفت حلقتها في سفراء: تُنشأ أو تُطابَق من جديد')
   where kind = 'section' and sufraa_id = p_circle and status = 'linked'
$$;
revoke all on function private.rakeeza_unlink_circle(uuid) from public, anon, authenticated;

create function private.soft_delete_circle(p_circle uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_out jsonb;
begin
  v_out := private.soft_delete_circle_d233(p_circle, p_reason);
  perform private.rakeeza_unlink_circle(p_circle);
  return v_out;
end
$$;

create function private.restore_deleted_circle(p_circle uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_out jsonb;
begin
  begin
    v_out := private.restore_deleted_circle_d233(p_circle);
  exception when unique_violation then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_restore_name_taken'));
  end;
  -- يعود الربط ما دامت الشعبة لم تُربط بحلقة أخرى منذ الحذف (لم تمر بها مزامنة)
  update private.rakeeza_links set status = 'linked', sufraa_id = p_circle, updated_at = now(),
         data = data - 'unlinked_circle' - 'reason'
   where kind = 'section' and status in ('review', 'skipped', 'create') and sufraa_id is null and data ->> 'unlinked_circle' = p_circle::text;
  return v_out;
end
$$;
revoke all on function private.soft_delete_circle(uuid, text), private.restore_deleted_circle(uuid) from public, anon;
grant execute on function private.soft_delete_circle(uuid, text), private.restore_deleted_circle(uuid) to authenticated;

-- (2) الشعب: لا تفعيل ولا إيقاف لحلقة محذوفة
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
      -- شعبة حُذفت حلقتها (spec/96): تبقى العلامة ما دامت بلا حلقة، لتعيد الاستعادة ربطها
      if v_found and l.sufraa_id is null and l.data ? 'unlinked_circle' then
        v_data := v_data || jsonb_build_object('unlinked_circle', l.data -> 'unlinked_circle');
      end if;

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


-- (3) الطلاب
create or replace function private.rakeeza_apply_student(p_student uuid, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.students;
  pr public.profiles;
  sd public.student_details;
  e jsonb;
  v_sec private.rakeeza_links;
  v_el private.rakeeza_links;
  v_enr public.enrollments;
  v_circle uuid;
  v_active_circles uuid[] := '{}';
  v_warn jsonb := '[]';
  v_rid uuid := (p_item ->> 'id')::uuid;
  v_applied jsonb;
  v_name text := btrim(coalesce(p_item ->> 'full_name', ''));
  v_hash text := nullif(p_item ->> 'id_hash', '');
  v_deleted boolean := coalesce((p_item ->> 'deleted')::boolean, false);
  v_expelled boolean := false;
  v_start date;
  v_end date;
  f record;
  v_dec text;
  n_enrolled int := 0; n_ended int := 0; n_profile int := 0; n_conflicts int := 0;
begin
  select * into s from public.students where id = p_student for update;
  select * into pr from public.profiles where id = s.profile_id for update;
  select * into sd from public.student_details where student_id = p_student;
  v_applied := coalesce((select l.data -> 'applied' from private.rakeeza_links l where l.kind = 'student' and l.rakeeza_id = v_rid), '{}');

  -- البيانات الشخصية: حقلاً حقلاً بقاعدة التعارض (المحذوف عندهم لا يغيّر بياناتنا)
  if not v_deleted then
    for f in
      select * from (values
        ('full_name', to_jsonb(pr.full_name), case when char_length(v_name) between 2 and 120 then to_jsonb(v_name) end),
        ('birth_date', to_jsonb(pr.birth_date::text), to_jsonb(nullif(p_item ->> 'birth_date', ''))),
        ('gender', to_jsonb(pr.gender), to_jsonb(case p_item ->> 'gender' when 'male' then 'm' when 'female' then 'f' end)),
        ('whatsapp', to_jsonb(sd.whatsapp), to_jsonb(private.rakeeza_e164(p_item ->> 'phone'))),
        ('guardian_phone', to_jsonb(sd.guardian_phone), to_jsonb(private.rakeeza_e164(p_item ->> 'guardian_phone'))),
        ('national_id', to_jsonb(pr.national_id_hash), to_jsonb(v_hash))
      ) as t(field, loc, rem)
    loop
      v_dec := private.rakeeza_decide('student', v_rid, p_student, f.field, pr.full_name, f.loc, f.rem, v_applied -> f.field,
                 case when f.field = 'national_id' then jsonb_build_object('id_enc', p_item ->> 'id_enc', 'id_last4', p_item ->> 'id_last4',
                                                                           'local_last4', pr.national_id_last4) else '{}' end,
                 -- هوية مسجَّلة لطالب آخر: تعارض للمراجعة لا تطبيق
                 case when f.field = 'national_id' and v_hash is not null
                           and exists (select 1 from public.profiles x where x.national_id_hash = v_hash and x.id <> pr.id)
                      then 'رقم الهوية مسجَّل لطالب آخر في سفراء' end);
      if v_dec = 'apply' then
        perform private.rakeeza_write_student_field(p_student, f.field, f.rem,
          jsonb_build_object('id_enc', p_item ->> 'id_enc', 'id_last4', p_item ->> 'id_last4'));
        n_profile := 1;
      elsif v_dec = 'conflict' then
        n_conflicts := n_conflicts + 1;
      end if;
      if v_dec in ('apply', 'same') then v_applied := v_applied || jsonb_build_object(f.field, f.rem); end if;
    end loop;
    update private.rakeeza_links set data = jsonb_set(data, '{applied}', v_applied, true) where kind = 'student' and rakeeza_id = v_rid;
  end if;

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

  -- شعبته النشطة تنتظر قرار المدير (مراجعة أو إنشاء؛ ومنها شعبة حُذفت حلقتها، spec/96): لا «غادر»
  if cardinality(v_active_circles) = 0 and s.status = 'active'
     and not exists (select 1 from public.enrollments x where x.student_id = p_student and x.status = 'active')
     and (v_deleted or not exists (
           select 1 from jsonb_array_elements(coalesce(p_item -> 'enrollments', '[]')) en
             join private.rakeeza_links x on x.kind = 'section' and x.rakeeza_id = (en ->> 'section_id')::uuid and x.status in ('review', 'create')
            where en ->> 'status' = 'active')) then
    update public.students set status = case when v_expelled and not v_deleted then 'expelled' else 'left' end, left_at = current_date
     where id = p_student;
  end if;

  return jsonb_build_object('enrolled', n_enrolled, 'ended', n_ended, 'profile', n_profile, 'conflicts', n_conflicts, 'warnings', v_warn);
end
$$;


-- (4) الروابط القائمة إلى حلقات محذوفة
select private.rakeeza_unlink_circle(c.id) from public.circles c where c.deleted_at is not null;
