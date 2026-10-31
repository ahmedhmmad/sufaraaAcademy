-- D80: تصدير تقرير الحلقة/الدورة الشهري (Excel و PDF) بصلاحية reports.export:
-- مدير الأكاديمية والسكرتير العام (G) للجميع، ومشرف المركز (C) لحلقات مركزه، والمعلم (O) لحلقاته هو فقط.
-- التصدير لحلقة وشهر مباشرة (لا يشترط بناء التقرير الشهري أولاً)، ويُحسب من السجلات وقت الطلب:
--   * التحفيظ: من/إلى (السورة والآية) لحفظ الشهر، وعدد صفحاته، وصفحات المراجعة، والحفظ بالكامل، وأيام الحضور، والملاحظات.
--   * الدورة: تاريخ ميلاد الطالب، وأيام حضوره وغيابه؛ وفي الترويسة الكتاب المقرر واسم الدورة وتاريخ بدايتها.
-- ملاحظات المعلم ووقت التحفيظ من التقرير الشهري إن وُجد.
-- القواعد:
--   * أيام الدوام: أيام انعقاد الحلقة في الشهر (يوم مجدول غير ملغى، من بداية الحلقة، حتى اليوم بتوقيت المركز).
--   * غياب المعلم: أيام الدوام التي ليس فيها إقرار حضور (present) لمعلم الحلقة الأساسي؛ ويوم اليوم بلا إقرار لا يُعدّ بعد.
--   * حضور الطالب: present و late؛ وغيابه: absent و excused (لم يحضر).
-- تاريخ الميلاد يُعاد في التصدير لمن يملك reports.export (مطلوب في تقرير الدورة)، وهو أوسع مما تعرضه شاشة الطالب
-- (students.read_pii)؛ قرار D80.

create function private.circle_month_main_teacher(p_circle uuid, p_from date, p_to date) returns uuid
language sql stable security definer set search_path = ''
as $$
  select ct.user_id from public.circle_teachers ct
  where ct.circle_id = p_circle and ct.kind = 'main'
    and ct.valid_from <= p_to and (ct.valid_to is null or ct.valid_to >= p_from)
  order by ct.valid_from desc limit 1
$$;

create function private.get_circle_month_export(p_circle uuid, p_period date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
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
    'report', case when r.id is null then null else jsonb_build_object('id', r.id, 'status', r.status, 'approved_at', r.approved_at) end,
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
$$;

-- الحلقات التي يملك المستخدم تصدير تقاريرها (للقائمة)
create function private.list_exportable_circles() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center', ce.name,
           'teacher', (select p.full_name from public.circle_teachers ct join public.profiles p on p.id = ct.user_id
                       where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from desc limit 1))
         order by ce.name, c.type, c.name), '[]'::jsonb)
  from public.circles c
  join public.centers ce on ce.id = c.center_id
  where c.active and private.has_circle_perm('reports.export', c.id)
$$;

create function public.get_circle_month_export(p_circle uuid, p_period date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_circle_month_export(p_circle, p_period) $$;
create function public.list_exportable_circles() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_exportable_circles() $$;

revoke all on function private.circle_month_main_teacher(uuid, date, date) from public, anon, authenticated;
revoke all on function private.get_circle_month_export(uuid, date), private.list_exportable_circles() from public, anon;
grant execute on function private.get_circle_month_export(uuid, date), private.list_exportable_circles() to authenticated;
revoke all on function public.get_circle_month_export(uuid, date), public.list_exportable_circles() from public, anon;
grant execute on function public.get_circle_month_export(uuid, date), public.list_exportable_circles() to authenticated;
