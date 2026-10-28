-- إقرار المعلم بالحضور ليوم يختاره (D54): هو الخطوة الأولى قبل أي رصد، ولا يظهر له طلاب الحلقة قبله.
-- يُسمح بيوم اليوم أو أيام سابقة ضمن نافذة المركز (settings.sync_backdate_days، الافتراضي 7).

drop function public.record_teacher_attendance(uuid);
drop function private.record_teacher_attendance(uuid);
drop function public.list_teacher_day();
drop function private.list_teacher_day();

-- نافذة الأيام السابقة المسموحة للمركز
create function private.teacher_backdate_days(p_center uuid) returns int
language sql stable security definer set search_path = ''
as $$ select coalesce((select (settings ->> 'sync_backdate_days')::int from public.centers where id = p_center), 7) $$;

create function private.record_teacher_attendance(p_client_op_id uuid, p_work_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_center uuid;
  v_today date;
  v_date date;
  a public.teacher_attendance;
begin
  if v_actor is null or not private.actor_ok(v_actor)
     or not private.role_scope_allows('teacher', 'teacher_attendance.record', 'self') then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'teacher_attendance.record'));
  end if;
  v_center := private.teacher_home_center(v_actor);
  if v_center is null then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'teacher_attendance.record'));
  end if;
  v_today := private.center_today(v_center);
  v_date := coalesce(p_work_date, v_today);
  if v_date > v_today or v_today - v_date > private.teacher_backdate_days(v_center) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date')));
  end if;

  select * into a from public.teacher_attendance where user_id = v_actor and work_date = v_date;
  if found then
    return to_jsonb(a) || jsonb_build_object('already_recorded', true);
  end if;
  if not exists (select 1 from private.teacher_due_circles(v_actor, v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_a_work_day'));
  end if;
  if private.is_day_closed(v_center, null, v_date) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'day_closed'));
  end if;
  begin
    insert into public.teacher_attendance (user_id, center_id, work_date, client_op_id)
    values (v_actor, v_center, v_date, p_client_op_id) returning * into a;
  exception when unique_violation then
    select * into a from public.teacher_attendance where user_id = v_actor and work_date = v_date;
    return to_jsonb(a) || jsonb_build_object('already_recorded', true);
  end;
  return to_jsonb(a) || jsonb_build_object('already_recorded', false);
end
$$;

create function private.list_teacher_day(p_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_center uuid;
  v_today date;
  v_date date;
  v_days int;
  a public.teacher_attendance;
begin
  if v_actor is null or not private.actor_ok(v_actor) or not private.role_scope_allows('teacher', 'teacher_attendance.record', 'self') then
    perform private.raise_error('forbidden');
  end if;
  v_center := private.teacher_home_center(v_actor);
  if v_center is null then perform private.raise_error('forbidden'); end if;
  v_today := private.center_today(v_center);
  v_days := private.teacher_backdate_days(v_center);
  v_date := coalesce(p_date, v_today);
  if v_date > v_today or v_today - v_date > v_days then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('date')));
  end if;
  select * into a from public.teacher_attendance where user_id = v_actor and work_date = v_date;
  return jsonb_build_object(
    'date', v_date,
    'today', v_today,
    'min_date', v_today - v_days,
    'attendance', case when a.id is null then null else to_jsonb(a) end,
    'work_enabled', a.id is not null and a.status in ('present', 'excused'),
    'circles', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id,
                                                  'closed', private.is_day_closed(c.center_id, c.id, v_date)) order by c.name), '[]')
      from private.teacher_due_circles(v_actor, v_date) d join public.circles c on c.id = d.circle_id),
    'cancelled_circles', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'reason', x.reason) order by c.name), '[]')
      from public.circle_cancellations x join public.circles c on c.id = x.circle_id
      join public.circle_teachers ct on ct.circle_id = c.id and ct.user_id = v_actor and ct.valid_from <= v_date and (ct.valid_to is null or ct.valid_to >= v_date)
      where x.work_date = v_date));
end
$$;

create function public.record_teacher_attendance(p_client_op_id uuid default null, p_work_date date default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.record_teacher_attendance(p_client_op_id, p_work_date) $$;
create function public.list_teacher_day(p_date date default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.list_teacher_day(p_date) $$;

-- شاشة الحلقة: لا يرى المعلم طلاب حلقته في يوم لم يُقرّ بحضوره فيه
create or replace function private.list_circle_day(p_circle uuid, p_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_date date;
  v_actor uuid := (select auth.uid());
  v_blocked boolean;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  v_date := coalesce(p_date, private.center_today(c.center_id));
  v_blocked := private.teaches_circle_for(v_actor, p_circle)
    and not private.has_permission('work.record_past_day', c.center_id)
    and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused'));
  return jsonb_build_object(
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id),
    'date', v_date,
    'attendance_required', v_blocked,
    'scheduled', exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from v_date)::smallint
                         and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date)),
    'cancelled', exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = v_date),
    'closed', private.is_day_closed(c.center_id, c.id, v_date),
    'students', case when v_blocked then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'name', p.full_name,
        'progress', (select jsonb_build_object('current_juz', sp.current_juz, 'quarters_in_current_juz', sp.quarters_in_current_juz,
                       'juz_limit_quarters', sp.juz_limit_quarters, 'juz_completion_pending', sp.juz_completion_pending,
                       'total_new_quarters', sp.total_new_quarters) from public.student_progress sp where sp.student_id = s.id),
        'attendance', (select jsonb_build_object('status', sa.status, 'note', sa.note) from public.student_attendance sa
                       where sa.student_id = s.id and sa.circle_id = c.id and sa.work_date = v_date),
        'work', (select coalesce(jsonb_agg(to_jsonb(w) order by w.entered_at), '[]') from public.student_work w
                 where w.student_id = s.id and w.circle_id = c.id and w.work_date = v_date and w.voided_at is null),
        'open_assignments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'work_date', a.work_date, 'quarters', a.quarters, 'note', a.note) order by a.work_date), '[]')
                             from public.student_work a where a.student_id = s.id and a.kind = 'new_assignment' and a.voided_at is null
                             and not exists (select 1 from public.student_work f where f.fulfills_id = a.id and f.voided_at is null))
      ) order by p.full_name), '[]')
      from public.enrollments e
      join public.students s on s.id = e.student_id
      join public.profiles p on p.id = s.profile_id
      where e.circle_id = c.id and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)) end);
end
$$;

revoke all on function private.teacher_backdate_days(uuid), private.record_teacher_attendance(uuid, date), private.list_teacher_day(date)
  from public, anon, authenticated;
grant execute on function private.record_teacher_attendance(uuid, date), private.list_teacher_day(date) to authenticated;
revoke all on function public.record_teacher_attendance(uuid, date), public.list_teacher_day(date) from public, anon, authenticated;
grant execute on function public.record_teacher_attendance(uuid, date), public.list_teacher_day(date) to authenticated;
