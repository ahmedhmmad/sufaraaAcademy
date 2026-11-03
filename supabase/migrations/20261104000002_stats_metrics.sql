-- 10-2 (spec/31، D97، 06 §2.7): مقاييس الفترة لكل حلقة بنطاق stats.read لكل مركز، للمقارنة بين الحلقات والمراكز.
-- الحفظ والمراجعة من المقدار المعتمد (D5)، والحضور = (حاضر + متأخر) ÷ (كل السجلات عدا المعذور)،
-- والأجزاء المتمَّة في الفترة من student_juz_completions، والخاتمون = طلاب أتمّوا الأجزاء الثلاثين حتى نهاية الفترة.
-- plan_completion غير ممكن: لا جدول خطط يومية في النظام (بند مؤجل 10-م). وD5-c غير مفعّل (D97).

create function private.stats_metrics(p_from date, p_to date, p_center uuid) returns jsonb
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
  return jsonb_build_object('from', v_from, 'to', v_to, 'circles', coalesce((
    select jsonb_agg(row order by row ->> 'center', row ->> 'circle') from (
      select jsonb_build_object(
        'circle_id', ci.id, 'circle', ci.name, 'type', ci.type, 'center_id', c.id, 'center', c.name,
        'students', (select count(*) from public.enrollments e where e.circle_id = ci.id and e.status = 'active'),
        'new_quarters', coalesce(w.new_q, 0), 'review_quarters', coalesce(w.review_q, 0), 'active_students', coalesce(w.workers, 0),
        'att_base', coalesce(a.base, 0), 'att_present', coalesce(a.present, 0),
        'juz_completed', (select count(*) from public.student_juz_completions j
                           where j.student_id in (select e.student_id from public.enrollments e where e.circle_id = ci.id and e.status = 'active')
                             and j.confirmed_at::date between v_from and v_to),
        'khatm_students', (select count(*) from (select j.student_id from public.student_juz_completions j
                            where j.student_id in (select e.student_id from public.enrollments e where e.circle_id = ci.id and e.status = 'active')
                              and j.confirmed_at::date <= v_to group by j.student_id having count(distinct j.juz) = 30) k)) as row
        from public.circles ci join public.centers c on c.id = ci.center_id
        left join lateral (select sum(quarters) filter (where kind = 'new_memorization') as new_q, sum(quarters) filter (where kind = 'review') as review_q,
                                  count(distinct student_id) as workers
                             from public.student_work where circle_id = ci.id and work_date between v_from and v_to and voided_at is null) w on true
        left join lateral (select count(*) filter (where status <> 'excused') as base, count(*) filter (where status in ('present', 'late')) as present
                             from public.student_attendance where circle_id = ci.id and work_date between v_from and v_to) a on true
       where ci.active and c.active and (p_center is null or c.id = p_center)
         and private.has_permission('stats.read', c.id, ci.type)
    ) t), '[]'::jsonb));
end
$$;
revoke all on function private.stats_metrics(date, date, uuid) from public, anon;
grant execute on function private.stats_metrics(date, date, uuid) to authenticated;
create function public.stats_metrics(p_from date default null, p_to date default null, p_center uuid default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.stats_metrics(p_from, p_to, p_center) $$;
revoke all on function public.stats_metrics(date, date, uuid) from public, anon;
grant execute on function public.stats_metrics(date, date, uuid) to authenticated;
