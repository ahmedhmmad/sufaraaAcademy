-- D108: «الدروس المنجزة» و«عدد اللقاءات» في التقرير الشهري (خطة spec/35). حقلان اختياريان على مستوى الحلقة؛
-- المعلم يكتبهما والنظام يقترح عدد اللقاءات من أيام الحضور المسجَّلة؛ ويُستوردان من Excel للأشهر السابقة.

alter table public.monthly_reports
  add column lessons_done text check (char_length(lessons_done) <= 1000),
  add column meetings_count int check (meetings_count between 0 and 31);

-- ---------------------------------------------------------------- الكتابة من المعلم (المسودة فقط)
create function private.set_monthly_report_summary(p_report uuid, p_lessons text, p_meetings int, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.monthly_reports;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved')); end if;
  perform private.require_circle_perm('recitation.write', r.circle_id);
  perform private.check_version(p_expected, r.version);
  if p_meetings is not null and (p_meetings < 0 or p_meetings > 31) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('meetings_count')));
  end if;
  if p_lessons is not null and char_length(p_lessons) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('lessons_done')));
  end if;
  update public.monthly_reports set lessons_done = nullif(btrim(p_lessons), ''), meetings_count = p_meetings where id = p_report;
  return private.get_monthly_report(p_report);
end
$$;
create function public.set_monthly_report_summary(p_report uuid, p_lessons text, p_meetings int, p_expected int default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_monthly_report_summary(p_report, p_lessons, p_meetings, p_expected) $$;

-- ---------------------------------------------------------------- القراءة: الحقلان والاقتراح
create or replace function private.get_monthly_report(p_report uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  r public.monthly_reports;
  c public.circles;
begin
  select * into r from public.monthly_reports where id = p_report;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_circle_perm('recitation.write', r.circle_id) or private.has_permission('circles.manage', r.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.write'));
  end if;
  select * into c from public.circles where id = r.circle_id;
  return jsonb_build_object(
    'report', to_jsonb(r),
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type),
    'center', (select jsonb_build_object('id', ce.id, 'name', ce.name) from public.centers ce where ce.id = r.center_id),
    'teacher', (select p.full_name from public.profiles p where p.id = r.teacher_id),
    'suggested_meetings', (select count(distinct a.work_date) from public.student_attendance a
                           where a.circle_id = r.circle_id and a.work_date >= r.period and a.work_date < (r.period + interval '1 month')::date),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('student_id', rr.student_id, 'name', p.full_name, 'new_quarters', rr.new_quarters,
        'review_quarters', rr.review_quarters, 'attendance_days', rr.attendance_days, 'completed_quran', rr.completed_quran,
        'teacher_notes', rr.teacher_notes) order by p.full_name)
      from public.monthly_report_rows rr join public.students s on s.id = rr.student_id join public.profiles p on p.id = s.profile_id
      where rr.report_id = r.id), '[]'),
    'can_manage', private.has_permission('circles.manage', r.center_id),
    'can_edit', r.status = 'draft' and private.has_circle_perm('recitation.write', r.circle_id)
  );
end
$$;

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
          'attendance_days', (select count(*) from public.student_attendance a where a.student_id = s.id and a.circle_id = c.id
                                and a.status in ('present', 'late') and a.work_date between v_from and v_to),
          'absence_days', (select count(*) from public.student_attendance a where a.student_id = s.id and a.circle_id = c.id
                             and a.status in ('absent', 'excused') and a.work_date between v_from and v_to),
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

-- ---------------------------------------------------------------- الاستيراد من Excel (أشهر سابقة)
-- p_rows: [{row, circle, period (أول الشهر), lessons_done, meetings_count}]. يُنشئ مسودة التقرير إن لم توجد (دون صفوف الطلاب،
-- تُبنى لاحقاً بالزر المعتاد) ويكتب الحقلين فقط. إعادة رفع الملف نفسه آمنة (تكتب القيم نفسها). المعتمَد يُرفض.
create function private.import_monthly_summary(p_center uuid, p_rows jsonb, p_dry_run boolean) returns jsonb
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
      select * into v_circle from public.circles where center_id = p_center and name = btrim(r ->> 'circle');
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
    select * into v_circle from public.circles where center_id = p_center and name = btrim(r ->> 'circle');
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
create function public.import_monthly_summary(p_center uuid, p_rows jsonb, p_dry_run boolean default true) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.import_monthly_summary(p_center, p_rows, p_dry_run) $$;

revoke all on function private.set_monthly_report_summary(uuid, text, int, int), private.import_monthly_summary(uuid, jsonb, boolean),
  public.set_monthly_report_summary(uuid, text, int, int), public.import_monthly_summary(uuid, jsonb, boolean) from public, anon;
grant execute on function private.set_monthly_report_summary(uuid, text, int, int), private.import_monthly_summary(uuid, jsonb, boolean),
  public.set_monthly_report_summary(uuid, text, int, int), public.import_monthly_summary(uuid, jsonb, boolean) to authenticated;
