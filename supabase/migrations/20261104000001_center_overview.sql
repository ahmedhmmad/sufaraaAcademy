-- 10-1 (spec/31، D97): لوحة الإدارة ومشرف المركز: سطر لكل مركز في نطاق stats.read لفترة
-- (الطلاب النشطون، ونسبة الحضور، والحفظ والمراجعة بالأرباع من المقدار المعتمد D5، والاختبارات المعتمدة ونسبة النجاح).

create function private.center_overview(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_from date := coalesce(p_from, date_trunc('month', current_date)::date);
  v_to date := coalesce(p_to, current_date);
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if v_to < v_from or v_to - v_from > 366 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  return jsonb_build_object('from', v_from, 'to', v_to, 'centers', coalesce((
    select jsonb_agg(row order by row ->> 'name') from (
      select jsonb_build_object(
        'id', c.id, 'name', c.name,
        'students', (select count(*) from public.students s where s.home_center_id = c.id and s.status = 'active'),
        'att_total', a.total, 'att_present', a.present,
        'new_quarters', coalesce(w.new_q, 0), 'review_quarters', coalesce(w.review_q, 0),
        'exams', coalesce(x.exams, 0), 'results', coalesce(x.results, 0), 'passed', coalesce(x.passed, 0)) as row
        from public.centers c
        left join lateral (select count(*) as total, count(*) filter (where status in ('present', 'late')) as present
                             from public.student_attendance where center_id = c.id and work_date between v_from and v_to) a on true
        left join lateral (select sum(quarters) filter (where kind = 'new_memorization') as new_q, sum(quarters) filter (where kind = 'review') as review_q
                             from public.student_work where center_id = c.id and work_date between v_from and v_to and voided_at is null) w on true
        left join lateral (select count(distinct e.id) as exams, count(r.id) as results, count(r.id) filter (where r.passed) as passed
                             from public.exams e left join public.exam_results r on r.exam_id = e.id
                            where e.center_id = c.id and e.status = 'approved' and e.approved_at::date between v_from and v_to) x on true
       where c.active and private.has_permission('stats.read', c.id)
    ) t), '[]'::jsonb));
end
$$;
revoke all on function private.center_overview(date, date) from public, anon;
grant execute on function private.center_overview(date, date) to authenticated;
create function public.center_overview(p_from date default null, p_to date default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.center_overview(p_from, p_to) $$;
revoke all on function public.center_overview(date, date) from public, anon;
grant execute on function public.center_overview(date, date) to authenticated;
