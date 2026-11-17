-- D114 (تتمة): الدورة الواحدة من الكتالوج قد تتكرر في المركز نفسه باسمها نفسه («دورة القراءة العربية» عند معلمتين)،
-- فلا يُشترط تفرّد اسم الدورة في المركز (بطلب المالك بعد رفض حذف «— إسلام الفيومي» من الاسم). تبقى حلقات التحفيظ
-- فريدة الاسم. وكل استيراد يطابق باسم الحلقة صار يمرّ بمحلِّل واحد: يقبل «الاسم»، أو «الاسم — الملاحظة»، أو
-- «الاسم — اسم المعلم»، وإن طابق أكثر من واحدة: «ambiguous_circle» (لا ربط عشوائي).
alter table public.circles drop constraint circles_center_id_name_key;
create unique index circles_hifz_name_key on public.circles (center_id, name) where type = 'hifz';
create index circles_center_name_idx on public.circles (center_id, name);

create function private.circle_by_name(p_center uuid, p_name text, p_active_only boolean default false) returns uuid
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_n int;
  v_id uuid;
  v_key text := lower(private.norm_ar_name(p_name));
begin
  select count(*), min(x.id::text)::uuid into v_n, v_id from (
    select distinct c.id from public.circles c
     where c.center_id = p_center and (not p_active_only or c.active)
       and (lower(private.norm_ar_name(c.name)) = v_key
            or lower(private.norm_ar_name(c.name || ' — ' || coalesce(c.group_note, ''))) = v_key
            or exists (select 1 from public.circle_teachers ct join public.profiles p on p.id = ct.user_id
                        where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null
                          and lower(private.norm_ar_name(c.name || ' — ' || p.full_name)) = v_key))) x;
  if v_n > 1 then perform private.raise_error('conflict', jsonb_build_object('reason', 'ambiguous_circle')); end if;
  return case when v_n = 1 then v_id end;
end
$$;
revoke all on function private.circle_by_name(uuid, text, boolean) from public, anon;
grant execute on function private.circle_by_name(uuid, text, boolean) to authenticated;

create or replace function private.import_place_in_circle(p_center uuid, p_username text, p_circle text, p_start date default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  p public.profiles;
  v_student uuid;
begin
  if not exists (
    select 1 from unnest(array['enrollments.manage', 'circles.manage']) perm, unnest(array[null, 'hifz', 'course']) t
     where private.has_permission(perm, p_center, t)
  ) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'enrollments.manage'));
  end if;
  if p_start is not null and (p_start > current_date or p_start < current_date - 366) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date')));
  end if;
  select * into c from public.circles where id = private.circle_by_name(p_center, p_circle, true);
  if not found then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_in_center')); end if;
  select * into p from public.profiles where username = lower(btrim(p_username));
  if not found then perform private.raise_error('not_found'); end if;
  select id into v_student from public.students where profile_id = p.id;
  if v_student is not null then
    if exists (select 1 from public.enrollments where student_id = v_student and circle_id = c.id and status = 'active') then
      return jsonb_build_object('circle', c.name, 'already', true);
    end if;
    return private.enroll_student(v_student, c.id, p_start, null) || jsonb_build_object('circle', c.name);
  end if;
  if exists (select 1 from public.circle_teachers where circle_id = c.id and user_id = p.id and valid_to is null) then
    return jsonb_build_object('circle', c.name, 'already', true);
  end if;
  return private.assign_circle_teacher(c.id, p.id,
           case when exists (select 1 from public.circle_teachers where circle_id = c.id and kind = 'main' and valid_to is null) then 'assistant' else 'main' end,
           p_start, null) || jsonb_build_object('circle', c.name);
end
$$;

CREATE OR REPLACE FUNCTION private.import_student_work(p_center uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean, p_allow_duplicate_file boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r jsonb;
  v_errors jsonb := '[]';
  v_seen text[] := '{}';
  v_key text;
  v_student uuid;
  v_circle uuid;
  v_quarters numeric;
  v_kind text;
  v_date date;
  v_job uuid;
  v_detail text;
  v_n int := 0;
begin
  perform private.require_perm('work.record_past_day', p_center);
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 1000));
  end if;
  if p_file_sha256 is null or p_file_sha256 !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file_sha256')));
  end if;
  if not coalesce(p_allow_duplicate_file, false) and exists (
       select 1 from public.import_jobs where center_id = p_center and kind = 'student_work' and file_sha256 = p_file_sha256 and status = 'applied') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'file_already_imported'));
  end if;

  -- المرور الأول: كل صف في نقطة حفظ تُلغى دائماً (تحقق فقط)، وتُجمع كل الأخطاء
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    begin
      select s.id into v_student from public.students s join public.profiles p on p.id = s.profile_id
      where p.username = lower(btrim(r ->> 'username')) and s.home_center_id = p_center;
      if v_student is null then perform private.raise_error('not_found', jsonb_build_object('reason', 'student_not_found')); end if;
      v_circle := private.circle_by_name(p_center, r ->> 'circle');
      if v_circle is null then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_found')); end if;
      v_date := (r ->> 'work_date')::date;
      v_quarters := (r ->> 'quarters')::numeric;
      v_kind := r ->> 'kind';
      v_key := concat_ws('|', v_student, v_circle, v_date, v_kind, v_quarters);
      if v_key = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      if exists (select 1 from public.student_work w where w.student_id = v_student and w.circle_id = v_circle and w.work_date = v_date
                 and w.kind = v_kind and w.quarters = v_quarters and w.voided_at is null) then
        perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_suspect'));
      end if;
      v_seen := v_seen || v_key;
      -- التحقق الكامل بقواعد الإدخال اليدوي، ثم إلغاء الأثر
      begin
        perform private.create_work_core(v_student, v_circle, v_date, v_kind, v_quarters, null, null, r ->> 'note', null, null, null, null);
        raise exception using errcode = 'P0002', message = 'dry_run_rollback';
      exception when sqlstate 'P0002' then
        null;
      end;
    exception
      when others then
        get stacked diagnostics v_detail = pg_exception_detail;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row', r -> 'row',
          'code', case when sqlstate = 'P0001' then sqlerrm else 'validation_failed' end,
          'reason', case when sqlstate = 'P0001' then (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end) else 'bad_value' end));
    end;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;

  -- المرور الثاني: التطبيق (ذري: أي فشل غير متوقع يُلغي الاستدعاء كله)
  insert into public.import_jobs (kind, center_id, file_sha256, row_count, created_by)
  values ('student_work', p_center, p_file_sha256, v_n, (select auth.uid())) returning id into v_job;
  for r in select * from jsonb_array_elements(p_rows) loop
    select s.id into v_student from public.students s join public.profiles p on p.id = s.profile_id
      where p.username = lower(btrim(r ->> 'username')) and s.home_center_id = p_center;
    v_circle := private.circle_by_name(p_center, r ->> 'circle');
    perform private.create_work_core(v_student, v_circle, (r ->> 'work_date')::date, r ->> 'kind', (r ->> 'quarters')::numeric,
                                     null, null, r ->> 'note', null, null, null, v_job);
  end loop;
  return jsonb_build_object('applied', true, 'job_id', v_job, 'errors', '[]'::jsonb, 'count', v_n);
end
$function$;

create or replace function private.import_monthly_summary(p_center uuid, p_rows jsonb, p_dry_run boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r jsonb;
  v_errors jsonb := '[]';
  v_seen text[] := '{}';
  v_key text;
  v_circle public.circles;
  v_period date;
  v_meet int;
  v_lessons text;
  v_rep public.monthly_reports;
  v_detail text;
  v_n int := 0;
begin
  perform private.require_perm('circles.manage', p_center);
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 1000));
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    begin
      select * into v_circle from public.circles where id = private.circle_by_name(p_center, r ->> 'circle');
      if not found then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_found')); end if;
      v_period := date_trunc('month', (r ->> 'period')::date)::date;
      if v_period > date_trunc('month', private.center_today(p_center))::date then
        perform private.raise_error('validation_failed', jsonb_build_object('reason', 'future_period'));
      end if;
      v_meet := nullif(r ->> 'meetings_count', '')::int;
      v_lessons := nullif(btrim(r ->> 'lessons_done'), '');
      if (v_meet is not null and (v_meet < 0 or v_meet > 31)) or char_length(coalesce(v_lessons, '')) > 1000 or (v_meet is null and v_lessons is null) then
        perform private.raise_error('validation_failed', jsonb_build_object('reason', 'bad_value'));
      end if;
      v_key := concat_ws('|', v_circle.id, v_period);
      if v_key = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      v_seen := v_seen || v_key;
      if exists (select 1 from public.monthly_reports m where m.circle_id = v_circle.id and m.period = v_period and m.status = 'approved') then
        perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved'));
      end if;
    exception
      when others then
        get stacked diagnostics v_detail = pg_exception_detail;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row', r -> 'row',
          'code', case when sqlstate = 'P0001' then sqlerrm else 'validation_failed' end,
          'reason', case when sqlstate = 'P0001' then (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end) else 'bad_value' end));
    end;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    select * into v_circle from public.circles where id = private.circle_by_name(p_center, r ->> 'circle');
    v_period := date_trunc('month', (r ->> 'period')::date)::date;
    select * into v_rep from public.monthly_reports where circle_id = v_circle.id and period = v_period for update;
    if not found then
      insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
      values (v_circle.id, p_center, coalesce(
                (select ct.user_id from public.circle_teachers ct where ct.circle_id = v_circle.id and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
                (select auth.uid())), v_period)
      returning * into v_rep;
    end if;
    update public.monthly_reports
      set lessons_done = coalesce(nullif(btrim(r ->> 'lessons_done'), ''), lessons_done),
          meetings_count = coalesce(nullif(r ->> 'meetings_count', '')::int, meetings_count)
      where id = v_rep.id;
  end loop;
  return jsonb_build_object('applied', true, 'errors', '[]'::jsonb, 'count', v_n);
end
$$;

create or replace function private.import_circle_dates(p_center uuid, p_rows jsonb, p_dry_run boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r jsonb;
  v_errors jsonb := '[]';
  v_seen uuid[] := '{}';
  v_ids uuid[] := '{}';
  c public.circles;
  v_id uuid;
  v_n2 int;
  v_start date;
  v_end date;
  v_detail text;
  v_n int := 0;
  v_teacher text;
  v_pass int;
  v_matches jsonb := '[]';
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 1000));
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    v_id := null;
    begin
      v_teacher := btrim(coalesce(r ->> 'teacher', ''));
      if v_teacher <> '' then
        -- الدورات أولاً، ثم كل الحلقات
        foreach v_pass in array array[1, 2] loop
          select count(*), min(x.id::text)::uuid into v_n2, v_id from (
            select distinct ci.id from public.circles ci
              join public.circle_teachers ct on ct.circle_id = ci.id and ct.kind = 'main' and ct.valid_to is null
              join public.profiles p on p.id = ct.user_id
             where ci.active and private.name_matches(p.full_name, v_teacher)
               and (v_pass = 2 or ci.type = 'course')
               and ci.center_id = p_center
               and private.has_permission('circles.manage', ci.center_id, ci.type)) x;
          exit when v_n2 > 0;
        end loop;
        if v_n2 > 1 then perform private.raise_error('conflict', jsonb_build_object('reason', 'ambiguous_teacher')); end if;
        if v_n2 = 0 then v_id := null; end if;
      end if;
      if v_id is null and v_teacher <> '' then
        perform private.raise_error('not_found', jsonb_build_object('reason', 'teacher_not_found'));
      end if;
      if v_id is null then
        v_id := private.circle_by_name(p_center, r ->> 'circle');
      end if;
      if v_id is null then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_found')); end if;
      select * into c from public.circles where id = v_id;
      perform private.require_perm('circles.manage', c.center_id, c.type);
      v_start := nullif(r ->> 'start_date', '')::date;
      v_end := nullif(r ->> 'end_date', '')::date;
      if (v_start is null and v_end is null) or (coalesce(v_start, c.start_date) is not null and v_end is not null and v_end < coalesce(v_start, c.start_date)) then
        perform private.raise_error('validation_failed', jsonb_build_object('reason', 'bad_value'));
      end if;
      if c.id = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      v_seen := v_seen || c.id;
      v_matches := v_matches || jsonb_build_array(jsonb_build_object('row', r -> 'row', 'circle', c.name, 'type', c.type,
        'teacher', (select p.full_name from public.circle_teachers ct join public.profiles p on p.id = ct.user_id
                     where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null limit 1)));
    exception
      when others then
        get stacked diagnostics v_detail = pg_exception_detail;
        v_id := null;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row', r -> 'row',
          'code', case when sqlstate = 'P0001' then sqlerrm else 'validation_failed' end,
          'reason', case when sqlstate = 'P0001' then (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end) else 'bad_value' end));
    end;
    v_ids := v_ids || v_id;
  end loop;

  if p_dry_run then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n, 'matches', v_matches);
  end if;

  v_n2 := 0;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n2 := v_n2 + 1;
    v_id := v_ids[v_n2];
    continue when v_id is null;
    v_start := nullif(r ->> 'start_date', '')::date;
    v_end := nullif(r ->> 'end_date', '')::date;
    update public.circles set start_date = coalesce(v_start, start_date), plan_end_date = coalesce(v_end, plan_end_date) where id = v_id;
    update public.courses set start_date = coalesce(v_start, start_date), end_date = coalesce(v_end, end_date) where circle_id = v_id;
  end loop;
  return jsonb_build_object('applied', true, 'errors', v_errors, 'count', v_n - jsonb_array_length(v_errors), 'matches', v_matches);
end
$$;
