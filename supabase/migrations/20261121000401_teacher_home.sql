-- D144 (spec/57، بطلب المالك 2026-11-21): الشاشة الرئيسية المختصرة للمعلم.
-- teacher_home: أرقام بطاقات «طلابي» و«إنجاز اليوم» لحلقات المعلم الحالية فقط، وحلقاته المنعقدة اليوم.
-- teacher_plan_progress: «متابعة الخطة»: خطة الشهر لكل طالب من طلاب حلقاته والمنجز منها (الحفظ الجديد في الشهر).
-- والمقاييس والمقارنة تشمل حلقات المعلم (صلاحية stats.read بنطاق حلقاته T: O قائمة في الكتالوج، والدالة كانت تقرأ نطاق المركز وحده).

-- النشط اليوم: من سُجّل له حفظ أو مراجعة أو قراءة أو تثبيت في ذلك اليوم
create function private.teacher_home(p_date date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_ids uuid[];
  v_date date;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select coalesce(array_agg(distinct ct.circle_id), '{}') into v_ids
    from public.circle_teachers ct join public.circles c on c.id = ct.circle_id
   where ct.user_id = v_me and ct.valid_to is null and c.active;
  v_date := coalesce(p_date, (select private.center_today(c.center_id) from public.circles c where c.id = any (v_ids) limit 1), current_date);
  return jsonb_build_object(
    'date', v_date,
    'circles', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type,
                  'center', (select ce.name from public.centers ce where ce.id = c.center_id),
                  'today', exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from v_date)::smallint
                                     and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date))
                           and not exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = v_date))
                  order by c.name) from public.circles c where c.id = any (v_ids)), '[]'),
    'enrolled', (select count(distinct e.student_id) from public.enrollments e where e.circle_id = any (v_ids) and e.status = 'active'),
    'active_today', (select count(distinct w.student_id) from public.student_work w
                      where w.circle_id = any (v_ids) and w.work_date = v_date and w.voided_at is null
                        and w.kind in ('new_memorization', 'review', 'reading', 'tathbeet')),
    'new_quarters', coalesce((select sum(w.quarters) from public.student_work w
                      where w.circle_id = any (v_ids) and w.work_date = v_date and w.voided_at is null and w.kind = 'new_memorization'), 0),
    'review_quarters', coalesce((select sum(w.quarters) from public.student_work w
                      where w.circle_id = any (v_ids) and w.work_date = v_date and w.voided_at is null and w.kind = 'review'), 0)
  );
end
$$;

create function private.teacher_plan_progress(p_month date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_from date := date_trunc('month', coalesce(p_month, current_date))::date;
  v_to date := (date_trunc('month', coalesce(p_month, current_date)) + interval '1 month')::date;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return jsonb_build_object('month', v_from, 'students', coalesce((
    select jsonb_agg(x order by x ->> 'circle', x ->> 'name') from (
      select distinct on (s.id) jsonb_build_object(
          'student_id', s.id, 'name', p.full_name, 'circle', c.name, 'circle_id', c.id,
          'plan_quarters', d.plan_quarters,
          'plan_this_month', d.plan_month is not null and date_trunc('month', d.plan_month) = v_from,
          'done_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.student_id = s.id and w.kind = 'new_memorization'
                                       and w.voided_at is null and w.work_date >= v_from and w.work_date < v_to), 0)) as x
        from public.circle_teachers ct
        join public.circles c on c.id = ct.circle_id and c.active and c.type = 'hifz'
        join public.enrollments e on e.circle_id = c.id and e.status = 'active'
        join public.students s on s.id = e.student_id
        join public.profiles p on p.id = s.profile_id
        left join public.student_details d on d.student_id = s.id
       where ct.user_id = v_me and ct.valid_to is null
       order by s.id, c.name
    ) t), '[]'));
end
$$;

create or replace function private.stats_metrics(p_from date, p_to date, p_center uuid) returns jsonb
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
         and (private.has_permission('stats.read', c.id, ci.type) or private.has_circle_perm('stats.read', ci.id))
    ) t), '[]'::jsonb));
end
$$;

revoke all on function private.teacher_home(date), private.teacher_plan_progress(date) from public, anon;
grant execute on function private.teacher_home(date), private.teacher_plan_progress(date) to authenticated;
create function public.teacher_home(p_date date default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_home(p_date) $$;
create function public.teacher_plan_progress(p_month date default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_plan_progress(p_month) $$;
revoke all on function public.teacher_home(date), public.teacher_plan_progress(date) from public, anon;
grant execute on function public.teacher_home(date), public.teacher_plan_progress(date) to authenticated;
