-- كشف الحضور الشهري (D57): حضور الطلاب على مستوى الحلقة/الدورة في شهر، وحضور المعلمين على مستوى المركز في شهر.
-- يحل محل عرض سجل شخص كامل: الشهر هو وحدة العرض.

create function public.student_attendance_register(p_circle uuid, p_month date)
returns jsonb language plpgsql stable security invoker set search_path = ''
as $$
declare
  c public.circles;
  v_today date;
  v_from date;
  v_to date;
begin
  select * into c from public.circles where id = p_circle;
  if not found then raise exception 'not_found'; end if;
  v_today := (now() at time zone coalesce((select timezone from public.centers where id = c.center_id), 'UTC'))::date;
  v_from := date_trunc('month', coalesce(p_month, v_today))::date;
  v_to := least((v_from + interval '1 month - 1 day')::date, v_today);
  return jsonb_build_object(
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id),
    'from', v_from, 'to', v_to,
    'days', (
      select coalesce(jsonb_agg(jsonb_build_object('date', d.day, 'scheduled', d.sched, 'cancelled', d.cancelled) order by d.day), '[]')
      from (
        select g::date as day,
          exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from g)::smallint
                  and sl.valid_from <= g::date and (sl.valid_to is null or sl.valid_to >= g::date)) as sched,
          exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = g::date) as cancelled
        from generate_series(v_from::timestamp, v_to::timestamp, interval '1 day') g
      ) d
      where d.sched or exists (select 1 from public.student_attendance sa where sa.circle_id = c.id and sa.work_date = d.day)),
    'students', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'name', p.full_name,
        'cells', (select coalesce(jsonb_object_agg(sa.work_date, sa.status), '{}'::jsonb) from public.student_attendance sa
                  where sa.student_id = s.id and sa.circle_id = c.id and sa.work_date between v_from and v_to)
      ) order by p.full_name), '[]')
      from public.enrollments e
      join public.students s on s.id = e.student_id
      join public.profiles p on p.id = s.profile_id
      where e.circle_id = c.id and e.start_date <= v_to and (e.end_date is null or e.end_date >= v_from)));
end
$$;

create function private.teacher_attendance_register(p_center uuid, p_type text, p_month date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  v_from date := date_trunc('month', coalesce(p_month, current_date))::date;
  v_to date := (date_trunc('month', coalesce(p_month, current_date)) + interval '1 month - 1 day')::date;
  v_rows jsonb;
  v_out jsonb := '[]';
begin
  if p_type is not null and p_type not in ('hifz', 'course') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('type')));
  end if;
  for r in
    select m.user_id, m.center_id, ce.name as center_name, p.full_name,
      exists (select 1 from public.circle_teachers ct join public.circles c on c.id = ct.circle_id
              where ct.user_id = m.user_id and ct.valid_to is null and (p_type is null or c.type = p_type)) as in_type
    from public.center_memberships m
    join public.centers ce on ce.id = m.center_id
    join public.profiles p on p.id = m.user_id
    where m.role = 'teacher' and m.active and (p_center is null or m.center_id = p_center)
      and private.has_permission('teacher_attendance.read', m.center_id)
    order by ce.name, p.full_name
  loop
    continue when p_type is not null and not r.in_type;
    v_rows := private.list_teacher_attendance(r.user_id, v_from, v_to);
    v_out := v_out || jsonb_build_object(
      'user_id', r.user_id, 'name', r.full_name, 'center_id', r.center_id, 'center_name', r.center_name,
      'cells', (select coalesce(jsonb_object_agg(x ->> 'date', x ->> 'status'), '{}'::jsonb) from jsonb_array_elements(v_rows) x));
  end loop;
  return jsonb_build_object('from', v_from, 'to', v_to, 'teachers', v_out);
end
$$;

create function public.teacher_attendance_register(p_center uuid, p_type text, p_month date)
returns jsonb language sql security invoker set search_path = '' as $$ select private.teacher_attendance_register(p_center, p_type, p_month) $$;

revoke all on function private.teacher_attendance_register(uuid, text, date) from public, anon, authenticated;
grant execute on function private.teacher_attendance_register(uuid, text, date) to authenticated;
revoke all on function public.teacher_attendance_register(uuid, text, date), public.student_attendance_register(uuid, date) from public, anon, authenticated;
grant execute on function public.teacher_attendance_register(uuid, text, date), public.student_attendance_register(uuid, date) to authenticated;
