-- D112: المطابقة باسم المعلم داخل المركز المختار فقط (بطلب المالك: «يتم مطابقة الاسم مع المركز»).
-- (1) تطبيع الاسم: الهمزات (أ إ آ ← ا)، والتاء المربوطة (ة ← ه)، والألف المقصورة (ى ← ي)، والتطويل والمسافات؛
-- (2) يكفي تطابق الاسم الأول والأخير (الاسم الثلاثي في النظام والرباعي في التقرير)؛
-- (3) عند تعدد حلقات المعلم تُفضَّل الدورات (الملف ملف دورات)، فإن بقي أكثر من واحدة: «ambiguous_teacher».
create or replace function private.norm_ar_name(p text) returns text
language sql immutable set search_path = ''
as $$
  select btrim(regexp_replace(translate(replace(coalesce(p, ''), 'ـ', ''), 'أإآةى', 'اااهي'), '\s+', ' ', 'g'))
$$;

create or replace function private.name_matches(p_full text, p_given text) returns boolean
language sql immutable set search_path = ''
as $$
  with a as (select regexp_split_to_array(private.norm_ar_name(p_full), ' ') as x),
       b as (select regexp_split_to_array(private.norm_ar_name(p_given), ' ') as y)
  select private.norm_ar_name(p_full) = private.norm_ar_name(p_given)
      or (cardinality(y) >= 2 and cardinality(x) >= 2 and x[1] = y[1] and x[cardinality(x)] = y[cardinality(y)])
  from a, b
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
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 1000));
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    v_id := null;
    begin
      select id into v_id from public.circles where center_id = p_center and name = btrim(r ->> 'circle');
      v_teacher := btrim(coalesce(r ->> 'teacher', ''));
      if v_id is null and v_teacher <> '' then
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
    exception
      when others then
        get stacked diagnostics v_detail = pg_exception_detail;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row', r -> 'row',
          'code', case when sqlstate = 'P0001' then sqlerrm else 'validation_failed' end,
          'reason', case when sqlstate = 'P0001' then (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end) else 'bad_value' end));
    end;
    v_ids := v_ids || v_id;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;

  v_n2 := 0;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n2 := v_n2 + 1;
    v_id := v_ids[v_n2];
    v_start := nullif(r ->> 'start_date', '')::date;
    v_end := nullif(r ->> 'end_date', '')::date;
    update public.circles set start_date = coalesce(v_start, start_date), plan_end_date = coalesce(v_end, plan_end_date) where id = v_id;
    update public.courses set start_date = coalesce(v_start, start_date), end_date = coalesce(v_end, end_date) where circle_id = v_id;
  end loop;
  return jsonb_build_object('applied', true, 'errors', '[]'::jsonb, 'count', v_n);
end
$$;


-- ---------------------------------------------------------------- D113: حذف حلقة أو دورة أُضيفت خطأً
-- بقاعدة المالك: «تُفرَّغ من الطلاب ثم تُحذف». الشرط: لا تسجيل نشط فيها، ولا أعمال ولا حضور ولا اختبارات ولا تقارير
-- ولا نتائج دورة. ما عدا ذلك (تسجيلات منتهية، ومعلمون، ومواعيد، وبيانات الدورة) يُحذف معها، ويبقى أثره في سجل التدقيق.
create function private.delete_circle(p_circle uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_course uuid;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if exists (select 1 from public.enrollments where circle_id = p_circle and status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_students'));
  end if;
  select id into v_course from public.courses where circle_id = p_circle;
  if exists (select 1 from public.student_work where circle_id = p_circle)
     or exists (select 1 from public.student_attendance where circle_id = p_circle)
     or exists (select 1 from public.exams where circle_id = p_circle or (v_course is not null and course_id = v_course))
     or exists (select 1 from public.monthly_reports where circle_id = p_circle)
     or (v_course is not null and (exists (select 1 from public.course_results where course_id = v_course)
                                   or exists (select 1 from public.course_assessments where course_id = v_course))) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_records'));
  end if;
  begin
    if v_course is not null then
      delete from public.course_graders where course_id = v_course;
      delete from public.course_feedback where course_id = v_course;
      delete from public.course_results_reopen_log where course_id = v_course;
      delete from public.courses where id = v_course;
    end if;
    delete from public.enrollments where circle_id = p_circle;
    delete from public.circle_teachers where circle_id = p_circle;
    delete from public.circle_schedule_slots where circle_id = p_circle;
    delete from public.circle_cancellations where circle_id = p_circle;
    delete from public.day_closures where circle_id = p_circle;
    delete from public.circles where id = p_circle;
  exception when foreign_key_violation then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_records'));
  end;
  return jsonb_build_object('deleted', true, 'id', p_circle, 'center_id', c.center_id, 'type', c.type);
end
$$;
create function public.delete_circle(p_circle uuid) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.delete_circle(p_circle) $$;
revoke all on function private.delete_circle(uuid), public.delete_circle(uuid) from public, anon;
grant execute on function private.delete_circle(uuid), public.delete_circle(uuid) to authenticated;
