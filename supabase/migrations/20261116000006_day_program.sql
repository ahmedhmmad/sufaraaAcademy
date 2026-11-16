-- D104: يوم الحلقة يعرض برنامج كل طالب وتقدمه فيه (القراءة العربية والتثبيت)

CREATE OR REPLACE FUNCTION private.list_circle_day(p_circle uuid, p_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        'program', e.program,
        'program_progress', (select jsonb_build_object('pages_done', pp.pages_done, 'total_pages', pp.total_pages, 'percent', pp.percent,
                               'last_page', pp.last_page, 'sessions', pp.sessions, 'completed_at', pp.completed_at)
                             from public.student_program_progress pp where pp.student_id = s.id and pp.program = e.program),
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
$function$;
