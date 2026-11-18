-- D122: «سجل متابعة الدورة» (spec/41، بطلب المالك 2026-11-18): صفحة الدورة تعرض سجل المتابعة الشهري كما يرسله المعلم،
-- ويُستورد ملف المعلم كما هو. ملف المعلم فيه أعداد شهرية (أيام الحضور والغياب) وسورة القراءة الحالية لكل طالب، لا أيام بعينها:
-- تُحفظ في سطر الطالب من التقرير الشهري، وتحل محل المحسوب من الحضور اليومي حين تُدخل.
alter table public.monthly_report_rows
  add column sheet_attendance int check (sheet_attendance between 0 and 31),
  add column sheet_absence int check (sheet_absence between 0 and 31),
  add column current_surah text check (char_length(current_surah) <= 60);

create or replace function private.get_circle_month_export(p_circle uuid, p_period date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c public.circles;
  v_from date;
  v_to date;
  v_until date;
  v_today date;
  v_teacher uuid;
  r public.monthly_reports;
  v_days date[];
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_circle_perm('reports.export', p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.export'));
  end if;
  if p_period is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period'))); end if;

  v_from := date_trunc('month', p_period)::date;
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  v_today := private.center_today(c.center_id);
  v_until := least(v_to, v_today);
  v_teacher := private.circle_month_main_teacher(p_circle, v_from, v_to);
  select * into r from public.monthly_reports where circle_id = p_circle and period = v_from;

  -- أيام انعقاد الحلقة في الشهر
  select coalesce(array_agg(d order by d), '{}') into v_days
  from generate_series(greatest(v_from, coalesce(c.start_date, v_from)), v_until, interval '1 day') g(dt)
  cross join lateral (select g.dt::date as d) x
  where exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from x.d)::smallint
                  and sl.valid_from <= x.d and (sl.valid_to is null or sl.valid_to >= x.d))
    and not exists (select 1 from public.circle_cancellations k where k.circle_id = c.id and k.work_date = x.d);

  return jsonb_build_object(
    'period', v_from,
    'period_end', v_to,
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'curriculum', c.curriculum,
                                 'code', (select p.code from public.programs p where p.id = c.program_id), 'sub_code', c.sub_code,
                                 'start_date', c.start_date, 'location', c.location, 'schedule_note', c.schedule_note),
    'center', (select jsonb_build_object('id', ce.id, 'name', ce.name) from public.centers ce where ce.id = c.center_id),
    'teacher', (select jsonb_build_object('id', p.id, 'name', p.full_name,
                         'whatsapp', coalesce(nullif(sd.whatsapp, ''), p.phone))
                from public.profiles p left join public.staff_details sd on sd.user_id = p.id where p.id = v_teacher),
    'report', case when r.id is null then null else jsonb_build_object('id', r.id, 'status', r.status, 'approved_at', r.approved_at, 'lessons_done', r.lessons_done, 'meetings_count', r.meetings_count) end,
    'suggested_meetings', (select count(distinct a.work_date) from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_to),
    'time', coalesce(nullif(btrim(r.memorization_time), ''),
                     (select string_agg(distinct to_char(sl.start_time, 'HH24:MI') || '–' || to_char(sl.end_time, 'HH24:MI'), '، ')
                      from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.valid_to is null and sl.start_time is not null),
                     nullif(btrim(c.schedule_note), '')),
    'working_days', cardinality(v_days),
    'teacher_absent_days', case when v_teacher is null then null else (
        select count(*) from unnest(v_days) d
        where not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher and ta.work_date = d and ta.status = 'present')
          and not (d = v_today and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher and ta.work_date = d))) end,
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
          'student_id', s.id,
          'name', p.full_name,
          'birth_date', p.birth_date,
          'program', (select e2.program from public.enrollments e2 where e2.student_id = s.id and e2.circle_id = c.id
                      order by (e2.status = 'active') desc, e2.start_date desc limit 1),
          'reading_from', (select min(w.start_idx) from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'reading'
                             and w.voided_at is null and w.work_date between v_from and v_to),
          'reading_to', (select max(w.end_idx) from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'reading'
                           and w.voided_at is null and w.work_date between v_from and v_to),
          'program_pages', coalesce((select sum(w.quarters) / 4 from public.student_work w where w.student_id = s.id and w.circle_id = c.id
                                      and w.kind in ('reading', 'tathbeet') and w.voided_at is null and w.work_date between v_from and v_to), 0),
          'program_percent', (select pp.percent from public.student_program_progress pp where pp.student_id = s.id
                                and pp.program = (select e3.program from public.enrollments e3 where e3.student_id = s.id and e3.circle_id = c.id
                                                  order by (e3.status = 'active') desc, e3.start_date desc limit 1)),
          'new_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.student_id = s.id and w.circle_id = c.id
                                     and w.kind = 'new_memorization' and w.voided_at is null and w.work_date between v_from and v_to), 0),
          'review_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.student_id = s.id and w.circle_id = c.id
                                     and w.kind = 'review' and w.voided_at is null and w.work_date between v_from and v_to), 0),
          'from_idx', (select w.start_idx from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'new_memorization'
                         and w.voided_at is null and w.start_idx is not null and w.work_date between v_from and v_to
                       order by w.work_date, w.entered_at limit 1),
          'to_idx', (select w.end_idx from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'new_memorization'
                       and w.voided_at is null and w.end_idx is not null and w.work_date between v_from and v_to
                     order by w.work_date desc, w.entered_at desc limit 1),
          'memorized_juz', nullif(greatest(coalesce(sd.memorized_juz, 0), coalesce(sp.juz_completed_count, 0)), 0),
          'completed_quran', coalesce(sp.completed_quran, false),
          'attendance_days', coalesce((select rr.sheet_attendance from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),
                               (select count(*) from public.student_attendance a where a.student_id = s.id and a.circle_id = c.id
                                and a.status in ('present', 'late') and a.work_date between v_from and v_to)),
          'absence_days', coalesce((select rr.sheet_absence from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),
                            (select count(*) from public.student_attendance a where a.student_id = s.id and a.circle_id = c.id
                             and a.status in ('absent', 'excused') and a.work_date between v_from and v_to)),
          'current_surah', (select rr.current_surah from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),
          'notes', (select rr.teacher_notes from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id)
        ) order by p.full_name)
      from (select distinct e.student_id from public.enrollments e
            where e.circle_id = c.id and e.start_date <= v_to and (e.end_date is null or e.end_date >= v_from)) en
      join public.students s on s.id = en.student_id
      join public.profiles p on p.id = s.profile_id
      left join public.student_details sd on sd.student_id = s.id
      left join public.student_progress sp on sp.student_id = s.id), '[]'::jsonb)
  );
end
$function$;

-- ---------------------------------------------------------------- استيراد سجل المتابعة
-- p_header: {start_date, curriculum, time_text, weekdays:[isodow], lessons_done, meetings_count}
-- p_rows: [{row, name, birth_date, attendance, absence, surah}]  — يُطابَق الطالب بالاسم بين طلاب الدورة في الشهر
create function private.import_course_sheet(p_circle uuid, p_period date, p_header jsonb, p_rows jsonb, p_apply boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_from date := date_trunc('month', p_period)::date;
  v_to date;
  v_rep public.monthly_reports;
  x jsonb;
  v_student uuid;
  v_n int;
  v_out jsonb := '[]';
  v_start date := nullif(p_header ->> 'start_date', '')::date;
  w int;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('circles.manage', c.center_id, c.type) or private.has_circle_perm('recitation.write', p_circle)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  if p_period is null or v_from > date_trunc('month', private.center_today(c.center_id))::date then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'future_period'));
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 200 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows')));
  end if;
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  if exists (select 1 from public.monthly_reports m where m.circle_id = c.id and m.period = v_from and m.status = 'approved') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved'));
  end if;

  if p_apply then
    -- بيانات الدورة من الترويسة: ما في الملف يُكتب، والفارغ لا يمحو
    update public.circles set start_date = coalesce(v_start, start_date),
      curriculum = coalesce(nullif(btrim(p_header ->> 'curriculum'), ''), curriculum)
     where id = c.id;
    if jsonb_typeof(p_header -> 'weekdays') = 'array' and jsonb_array_length(p_header -> 'weekdays') > 0
       and not exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.valid_to is null) then
      for w in select (jsonb_array_elements_text(p_header -> 'weekdays'))::int loop
        if w between 1 and 7 then
          insert into public.circle_schedule_slots (circle_id, weekday, valid_from, created_by)
          values (c.id, w, coalesce(v_start, (select start_date from public.circles where id = c.id), v_from), (select auth.uid()));
        end if;
      end loop;
    end if;
    select * into v_rep from public.monthly_reports where circle_id = c.id and period = v_from for update;
    if not found then
      insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
      values (c.id, c.center_id, coalesce(
                (select ct.user_id from public.circle_teachers ct where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
                (select auth.uid())), v_from)
      returning * into v_rep;
    end if;
    update public.monthly_reports set
      lessons_done = coalesce(nullif(btrim(p_header ->> 'lessons_done'), ''), lessons_done),
      meetings_count = coalesce(case when (p_header ->> 'meetings_count') ~ '^[0-9]{1,2}$' and (p_header ->> 'meetings_count')::int <= 31 then (p_header ->> 'meetings_count')::int end, meetings_count),
      memorization_time = coalesce(nullif(left(btrim(p_header ->> 'time_text'), 120), ''), memorization_time)
     where id = v_rep.id;
  end if;

  for x in select * from jsonb_array_elements(p_rows) loop
    select count(*), (min(s.id::text))::uuid into v_n, v_student
      from public.enrollments e join public.students s on s.id = e.student_id join public.profiles p on p.id = s.profile_id
     where e.circle_id = c.id and e.start_date <= v_to and (e.end_date is null or e.end_date >= v_from)
       and private.norm_ar_name(p.full_name) = private.norm_ar_name(x ->> 'name');
    if v_n <> 1 then v_student := null; end if;
    if p_apply and v_student is not null then
      insert into public.monthly_report_rows (report_id, student_id, sheet_attendance, sheet_absence, current_surah)
      values (v_rep.id, v_student, nullif(x ->> 'attendance', '')::int, nullif(x ->> 'absence', '')::int, nullif(btrim(x ->> 'surah'), ''))
      on conflict (report_id, student_id) do update set sheet_attendance = excluded.sheet_attendance, sheet_absence = excluded.sheet_absence,
        current_surah = excluded.current_surah;
      -- تاريخ الميلاد الكامل يُكمَّل لمن لا تاريخ له
      update public.profiles p set birth_date = (x ->> 'birth_date')::date
        from public.students s where s.id = v_student and p.id = s.profile_id and p.birth_date is null
         and (x ->> 'birth_date') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$';
    end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('row', x -> 'row', 'name', x ->> 'name',
      'status', case when v_n = 1 then 'match' when v_n > 1 then 'ambiguous' else 'not_found' end));
  end loop;
  return jsonb_build_object('applied', p_apply, 'period', v_from, 'rows', v_out);
end
$$;
create function public.import_course_sheet(p_circle uuid, p_period date, p_header jsonb, p_rows jsonb, p_apply boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.import_course_sheet(p_circle, p_period, p_header, p_rows, p_apply) $$;
revoke all on function private.import_course_sheet(uuid, date, jsonb, jsonb, boolean), public.import_course_sheet(uuid, date, jsonb, jsonb, boolean) from public, anon;
grant execute on function private.import_course_sheet(uuid, date, jsonb, jsonb, boolean), public.import_course_sheet(uuid, date, jsonb, jsonb, boolean) to authenticated;

-- ---------------------------------------------------------------- تعديل سطر طالب في السجل من صفحة الدورة
create function private.set_course_sheet_row(p_circle uuid, p_period date, p_student uuid, p_attendance int, p_absence int, p_surah text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles; v_rep public.monthly_reports; v_from date := date_trunc('month', p_period)::date;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('circles.manage', c.center_id, c.type) or private.has_circle_perm('recitation.write', p_circle)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  select * into v_rep from public.monthly_reports where circle_id = c.id and period = v_from for update;
  if found and v_rep.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved')); end if;
  if not found then
    insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
    values (c.id, c.center_id, coalesce(
              (select ct.user_id from public.circle_teachers ct where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
              (select auth.uid())), v_from)
    returning * into v_rep;
  end if;
  begin
    insert into public.monthly_report_rows (report_id, student_id, sheet_attendance, sheet_absence, current_surah)
    values (v_rep.id, p_student, p_attendance, p_absence, nullif(btrim(p_surah), ''))
    on conflict (report_id, student_id) do update set sheet_attendance = excluded.sheet_attendance, sheet_absence = excluded.sheet_absence,
      current_surah = excluded.current_surah;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('attendance', 'absence', 'surah')));
  end;
  return jsonb_build_object('student_id', p_student, 'period', v_from);
end
$$;
create function public.set_course_sheet_row(p_circle uuid, p_period date, p_student uuid, p_attendance int, p_absence int, p_surah text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_course_sheet_row(p_circle, p_period, p_student, p_attendance, p_absence, p_surah) $$;
revoke all on function private.set_course_sheet_row(uuid, date, uuid, int, int, text), public.set_course_sheet_row(uuid, date, uuid, int, int, text) from public, anon;
grant execute on function private.set_course_sheet_row(uuid, date, uuid, int, int, text), public.set_course_sheet_row(uuid, date, uuid, int, int, text) to authenticated;
