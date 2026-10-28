-- تقارير سجل الحضور (D56): حضور المعلمين (من إقرارهم) وحضور الطلاب (من رصد المعلمين) مجمَّعة في فترة، بحسب صلاحيات القارئ.
-- حضور الطلاب: invoker فتسري RLS (يرى كل قارئ طلاب نطاقه فقط). حضور المعلمين: يتحقق من teacher_attendance.read لكل مركز.

create function public.student_attendance_report(p_center uuid, p_circle uuid, p_type text, p_from date, p_to date)
returns jsonb language plpgsql stable security invoker set search_path = ''
as $$
declare v_out jsonb;
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 or (p_type is not null and p_type not in ('hifz', 'course')) then
    raise exception 'validation_failed';
  end if;
  with scope as (
    select e.student_id, e.circle_id, c.name as circle_name, c.center_id, ce.name as center_name
    from public.enrollments e
    join public.circles c on c.id = e.circle_id
    join public.centers ce on ce.id = c.center_id
    where (p_center is null or c.center_id = p_center) and (p_circle is null or c.id = p_circle) and (p_type is null or c.type = p_type)
      and e.start_date <= p_to and (e.end_date is null or e.end_date >= p_from)
  ),
  att as (
    select sa.student_id, sa.circle_id, sa.status, sa.work_date
    from public.student_attendance sa join scope s on s.student_id = sa.student_id and s.circle_id = sa.circle_id
    where sa.work_date between p_from and p_to
  ),
  per as (
    select s.student_id, s.circle_id, s.circle_name, s.center_id, s.center_name, p.full_name as name,
      count(a.*) filter (where a.status = 'present') as present,
      count(a.*) filter (where a.status = 'late') as late,
      count(a.*) filter (where a.status = 'absent') as absent,
      count(a.*) filter (where a.status = 'excused') as excused,
      max(a.work_date) filter (where a.status = 'absent') as last_absent
    from scope s
    join public.students st on st.id = s.student_id
    join public.profiles p on p.id = st.profile_id
    left join att a on a.student_id = s.student_id and a.circle_id = s.circle_id
    group by s.student_id, s.circle_id, s.circle_name, s.center_id, s.center_name, p.full_name
  )
  select jsonb_build_object(
    'students', (select coalesce(jsonb_agg(to_jsonb(per) order by per.absent desc, per.name), '[]') from per),
    'days', (select coalesce(jsonb_agg(jsonb_build_object('date', d.work_date, 'present', d.present, 'late', d.late, 'absent', d.absent, 'excused', d.excused) order by d.work_date), '[]')
             from (select work_date, count(*) filter (where status = 'present') as present, count(*) filter (where status = 'late') as late,
                          count(*) filter (where status = 'absent') as absent, count(*) filter (where status = 'excused') as excused
                   from att group by work_date) d)
  ) into v_out;
  return v_out;
end
$$;

create function private.teacher_attendance_report(p_center uuid, p_type text, p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  v_rows jsonb;
  v_out jsonb := '[]';
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 or (p_type is not null and p_type not in ('hifz', 'course')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('from', 'to', 'type')));
  end if;
  for r in
    select m.user_id, m.center_id, ce.name as center_name, p.full_name,
      coalesce((select jsonb_agg(distinct c.name) from public.circle_teachers ct join public.circles c on c.id = ct.circle_id
                where ct.user_id = m.user_id and ct.valid_to is null and c.center_id = m.center_id and (p_type is null or c.type = p_type)), '[]') as circles,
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
    v_rows := private.list_teacher_attendance(r.user_id, p_from, p_to);
    v_out := v_out || jsonb_build_object(
      'user_id', r.user_id, 'name', r.full_name, 'center_id', r.center_id, 'center_name', r.center_name, 'circles', r.circles,
      'due', (select count(*) from jsonb_array_elements(v_rows) x where (x ->> 'due')::boolean),
      'present', (select count(*) from jsonb_array_elements(v_rows) x where x ->> 'status' = 'present'),
      'excused', (select count(*) from jsonb_array_elements(v_rows) x where x ->> 'status' = 'excused'),
      'absent', (select count(*) from jsonb_array_elements(v_rows) x where x ->> 'status' = 'absent'),
      'unrecorded', (select count(*) from jsonb_array_elements(v_rows) x where x ->> 'status' = 'unrecorded'),
      'pending', (select count(*) from jsonb_array_elements(v_rows) x where x ->> 'status' = 'pending'));
  end loop;
  return v_out;
end
$$;

create function public.teacher_attendance_report(p_center uuid, p_type text, p_from date, p_to date)
returns jsonb language sql security invoker set search_path = '' as $$ select private.teacher_attendance_report(p_center, p_type, p_from, p_to) $$;

revoke all on function private.teacher_attendance_report(uuid, text, date, date) from public, anon, authenticated;
grant execute on function private.teacher_attendance_report(uuid, text, date, date) to authenticated;
revoke all on function public.teacher_attendance_report(uuid, text, date, date), public.student_attendance_report(uuid, uuid, text, date, date) from public, anon, authenticated;
grant execute on function public.teacher_attendance_report(uuid, text, date, date), public.student_attendance_report(uuid, uuid, text, date, date) to authenticated;
