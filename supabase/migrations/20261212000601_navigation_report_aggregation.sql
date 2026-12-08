CREATE OR REPLACE FUNCTION private.stats_metrics(p_from date, p_to date, p_center uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_from date := coalesce(p_from, date_trunc('month', current_date)::date);
  v_to date := coalesce(p_to, current_date);
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if v_to < v_from or v_to - v_from > 366 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  return jsonb_build_object('from', v_from, 'to', v_to, 'circles', coalesce((
    with completions as materialized (
      select student_id, count(*) filter (where confirmed_at::date >= v_from) as completed,
             count(distinct juz) = 30 as khatm
      from public.student_juz_completions
      where confirmed_at::date <= v_to
      group by student_id
    ), circle_completions as (
      select e.circle_id, sum(j.completed) as completed, count(*) filter (where j.khatm) as khatm
      from public.enrollments e join completions j on j.student_id = e.student_id
      where e.status = 'active'
      group by e.circle_id
    )
    select jsonb_agg(row order by row ->> 'center', row ->> 'circle') from (
      select jsonb_build_object(
        'circle_id', ci.id, 'circle', ci.name, 'type', ci.type, 'center_id', c.id, 'center', c.name,
        'students', (select count(*) from public.enrollments e where e.circle_id = ci.id and e.status = 'active'),
        'new_quarters', coalesce(w.new_q, 0), 'review_quarters', coalesce(w.review_q, 0), 'active_students', coalesce(w.workers, 0),
        'att_base', coalesce(a.base, 0), 'att_present', coalesce(a.present, 0),
        'juz_completed', coalesce(j.completed, 0), 'khatm_students', coalesce(j.khatm, 0)) as row
        from public.circles ci join public.centers c on c.id = ci.center_id
        left join circle_completions j on j.circle_id = ci.id
        left join lateral (select sum(quarters) filter (where kind = 'new_memorization') as new_q, sum(quarters) filter (where kind = 'review') as review_q,
                                  count(distinct student_id) as workers
                             from public.student_work where circle_id = ci.id and work_date between v_from and v_to and voided_at is null) w on true
        left join lateral (select count(*) filter (where status <> 'excused') as base, count(*) filter (where status in ('present', 'late')) as present
                             from public.student_attendance where circle_id = ci.id and work_date between v_from and v_to) a on true
       where ci.active and c.active and (p_center is null or c.id = p_center)
         and ((select private.has_permission('stats.read', null)) or private.has_permission('stats.read', c.id, ci.type) or private.has_circle_perm('stats.read', ci.id))
    ) t), '[]'::jsonb));
end
$function$;

-- Evaluate the existing report visibility predicate once per report.
alter policy monthly_report_rows_select on public.monthly_report_rows using (
  report_id in (
    select r.id from public.monthly_reports r
    where private.has_circle_perm('recitation.write', r.circle_id)
       or private.has_permission('circles.manage', r.center_id)
  )
);
