-- D164: «لوحة الأوائل» كانت فارغة للمعلم: صلاحيته stats.read بنطاق حلقاته (T: O) ولا يراها has_permission بنطاق المركز.
-- فتشمل طلاب حلقاته النشطة كما في stats_metrics (20261121000401_teacher_home.sql).
CREATE OR REPLACE FUNCTION private.get_leaderboard(p_from date, p_to date, p_center uuid, p_program text, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_from date := coalesce(p_from, date_trunc('month', current_date)::date);
  v_to date := coalesce(p_to, current_date);
  v_w jsonb;
  v_rows jsonb;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if v_to < v_from or v_to - v_from > 366 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  if p_program is not null and not exists (select 1 from public.hifz_programs h where h.code = p_program) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
  end if;
  select weights into v_w from public.ranking_config where id = 1;

  select coalesce(jsonb_agg(x order by (x ->> 'score')::numeric desc, x ->> 'name'), '[]'::jsonb) into v_rows from (
    select jsonb_build_object(
      'student_id', s.id, 'name', p.full_name, 'center', ce.name, 'program', m.program,
      'new_pages', m.new_p, 'review_pages', m.rev_p, 'reading_pages', m.read_p, 'tathbeet_pages', m.tath_p,
      'work_days', m.wdays, 'sessions', m.sessions, 'attendance_days', coalesce(a.days, 0),
      'score', round(
          m.new_p * coalesce((v_w ->> 'new_pages')::numeric, 0) + m.rev_p * coalesce((v_w ->> 'review_pages')::numeric, 0)
        + m.read_p * coalesce((v_w ->> 'reading_pages')::numeric, 0) + m.tath_p * coalesce((v_w ->> 'tathbeet_pages')::numeric, 0)
        + m.wdays * coalesce((v_w ->> 'work_days')::numeric, 0) + coalesce(a.days, 0) * coalesce((v_w ->> 'attendance_days')::numeric, 0), 2)) as x
    from public.students s
    join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = s.home_center_id
    cross join lateral (
      select coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0) / 4 as new_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'review'), 0) / 4 as rev_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'reading'), 0) / 4 as read_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'tathbeet'), 0) / 4 as tath_p,
             count(distinct w.work_date) as wdays,
             count(*) filter (where w.kind <> 'new_assignment') as sessions,
             (select e.program from public.enrollments e where e.student_id = s.id and e.status = 'active' order by e.start_date desc limit 1) as program
      from public.student_work w
      where w.student_id = s.id and w.voided_at is null and w.kind <> 'new_assignment' and w.work_date between v_from and v_to) m0
    left join lateral (select count(*) as days from public.student_attendance sa
                        where sa.student_id = s.id and sa.status in ('present', 'late') and sa.work_date between v_from and v_to) a0 on true
    -- D161: التقارير الشهرية المستوردة لأشهر الفترة التي لا أعمال مسجلة فيها للطالب (فلا يُحسب الشهر مرتين)
    left join lateral (
      select coalesce(sum(mr.new_quarters), 0) / 4 as new_p, coalesce(sum(mr.review_quarters), 0) / 4 as rev_p,
             coalesce(sum(coalesce(mr.attendance_days, 0)), 0) as days, count(*) as months
        from public.monthly_report_rows mr join public.monthly_reports rep on rep.id = mr.report_id
       where mr.student_id = s.id and rep.period between date_trunc('month', v_from)::date and v_to
         and not exists (select 1 from public.student_work w2 where w2.student_id = s.id and w2.voided_at is null
                           and w2.work_date >= rep.period and w2.work_date < (rep.period + interval '1 month'))) r on true
    cross join lateral (select m0.new_p + r.new_p as new_p, m0.rev_p + r.rev_p as rev_p, m0.read_p, m0.tath_p, m0.wdays,
                               m0.sessions + r.months as sessions, m0.program) m
    cross join lateral (select coalesce(a0.days, 0) + r.days as days) a
    where s.status = 'active' and (p_center is null or s.home_center_id = p_center)
      and (private.has_permission('stats.read', s.home_center_id)
           or exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = 'active'
                        and private.has_circle_perm('stats.read', e.circle_id)))
      and (p_program is null or m.program = p_program)
      and (m.sessions > 0 or coalesce(a.days, 0) > 0)
    order by (m.new_p * coalesce((v_w ->> 'new_pages')::numeric, 0) + m.rev_p * coalesce((v_w ->> 'review_pages')::numeric, 0)
            + m.read_p * coalesce((v_w ->> 'reading_pages')::numeric, 0) + m.tath_p * coalesce((v_w ->> 'tathbeet_pages')::numeric, 0)
            + m.wdays * coalesce((v_w ->> 'work_days')::numeric, 0) + coalesce(a.days, 0) * coalesce((v_w ->> 'attendance_days')::numeric, 0)) desc
    limit greatest(1, least(coalesce(p_limit, 200), 1000))) t;

  return jsonb_build_object('from', v_from, 'to', v_to, 'weights', v_w, 'rows', v_rows);
end
$function$

;
