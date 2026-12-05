-- D(xxx) / spec/103: تقرير تسجيل الحلقات اليومي لشاشة «متابعة التسجيل» (قراءة فقط).
-- لكل حلقة نشطة بنطاق stats.read وكل يوم في الفترة: المنضمّون (حالة «مسجّل» اليوم، D244) والمسجَّلون
-- (حضور بأي حالة غائب/معذور/نشاط، أو عمل غير ملغى في التحفيظ وحده D55، أو حضور أسبوعي يُغلق اليوم) وعلامة «لا حصة».
-- الحلقة الأسبوعية (D245): الحصة هي يوم نهاية الأسبوع المرصود وحده؛ وتأخّرها عن الرصد في weekly_overdue_days.

create function private.circle_recording_report(p_from date, p_to date, p_center uuid, p_kind text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_from date := coalesce(p_from, current_date - 6);
  v_to date := coalesce(p_to, current_date);
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if v_to < v_from or v_to - v_from + 1 > 125 or (p_kind is not null and p_kind not in ('hifz', 'course')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  return jsonb_build_object('from', v_from, 'to', v_to, 'circles', coalesce((
    select jsonb_agg(r.row order by r.row ->> 'center', r.row ->> 'circle') from (
      select jsonb_build_object(
        'circle_id', ci.id, 'circle', ci.name, 'kind', ci.type, 'center_id', c.id, 'center', c.name,
        'weekly', ci.recording_mode = 'weekly',
        'weekly_overdue_days', case when ci.recording_mode = 'weekly' then (
            select nullif(greatest(private.center_today(c.id) - coalesce(max(wa.week_end) + 7, ci.recording_mode_since, private.center_today(c.id)), 0), 0)
              from public.weekly_attendance wa where wa.circle_id = ci.id) end,
        'days', (
          select jsonb_agg(jsonb_build_object(
                   'day', g.day, 'enrolled', x.enrolled, 'recorded', x.recorded,
                   'no_session', x.recorded = 0 and (ci.recording_mode = 'weekly' or not (x.scheduled and not x.cancelled))) order by g.day)
            from (select gs::date as day from generate_series(v_from, v_to, interval '1 day') gs) g
            cross join lateral (
              with rec as (
                select a.student_id from public.student_attendance a where a.circle_id = ci.id and a.work_date = g.day
                union
                select w.student_id from public.student_work w
                 where ci.type = 'hifz' and w.circle_id = ci.id and w.work_date = g.day and w.voided_at is null
                union
                select wk.student_id from public.weekly_attendance wk where wk.circle_id = ci.id and wk.week_end = g.day),
              roster as (
                select e.student_id from public.enrollments e
                 where e.circle_id = ci.id and e.start_date <= g.day and (e.end_date is null or e.end_date >= g.day)
                   and private.enrollment_state_at(e.id, g.day) = 'regular')
              select (select count(*) from rec)::int as recorded,
                     (select count(*) from (select student_id from roster union select student_id from rec) u)::int as enrolled,
                     exists (select 1 from public.circle_schedule_slots sl
                              where sl.circle_id = ci.id and sl.weekday = extract(isodow from g.day)::smallint
                                and sl.valid_from <= g.day and (sl.valid_to is null or sl.valid_to >= g.day)) as scheduled,
                     exists (select 1 from public.circle_cancellations cx where cx.circle_id = ci.id and cx.work_date = g.day) as cancelled
            ) x)
      ) as row
        from public.circles ci join public.centers c on c.id = ci.center_id
       where ci.active and c.active
         and (p_center is null or c.id = p_center)
         and (p_kind is null or ci.type = p_kind)
         and private.has_permission('stats.read', c.id, ci.type)
    ) r), '[]'::jsonb));
end
$$;
revoke all on function private.circle_recording_report(date, date, uuid, text) from public, anon;
grant execute on function private.circle_recording_report(date, date, uuid, text) to authenticated;
create function public.circle_recording_report(p_from date default null, p_to date default null, p_center uuid default null, p_kind text default null)
returns jsonb language sql stable security invoker set search_path = ''
as $$ select private.circle_recording_report(p_from, p_to, p_center, p_kind) $$;
revoke all on function public.circle_recording_report(date, date, uuid, text) from public, anon;
grant execute on function public.circle_recording_report(date, date, uuid, text) to authenticated;
