-- Dashboard aggregates retain the caller's row policies and use the active role's centers.
create function public.center_dashboard_indicators(p_centers uuid[], p_day date)
returns table(students bigint, teachers bigint, work bigint, att_present bigint, att_total bigint,
              scoring bigint, scored bigint, scheduled bigint)
language sql stable security invoker set search_path = '' as $$
  select
    (select count(*) from public.students where home_center_id = any(p_centers) and status = 'active'),
    (select count(*) from public.teacher_attendance where center_id = any(p_centers) and work_date = p_day and status in ('present','excused')),
    (select count(*) from public.student_work where center_id = any(p_centers) and work_date = p_day and voided_at is null),
    a.present, a.total, x.scoring, x.scored, x.scheduled
  from (select count(*) filter (where status in ('present','late')) as present, count(*) as total
        from public.student_attendance where center_id = any(p_centers) and work_date = p_day) a
  cross join (select count(*) filter (where status='scoring') as scoring,
                     count(*) filter (where status='scored') as scored,
                     count(*) filter (where status='scheduled') as scheduled
              from public.exams where center_id = any(p_centers) and status in ('scoring','scored','scheduled')) x;
$$;
revoke all on function public.center_dashboard_indicators(uuid[], date) from public, anon;
grant execute on function public.center_dashboard_indicators(uuid[], date) to authenticated;
notify pgrst, 'reload schema';
