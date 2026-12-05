-- D248 / spec/103: تقرير تسجيل الحلقات اليومي لشاشة «متابعة التسجيل» (قراءة فقط).
-- لكل حلقة نشطة بنطاق stats.read وكل يوم في الفترة: المنضمّون (حالة «مسجّل» اليوم، D244) والمسجَّلون
-- (حضور بأي حالة غائب/معذور/نشاط، أو عمل غير ملغى في التحفيظ وحده D55، أو حضور أسبوعي يُغلق اليوم) وعلامة «لا حصة».
-- الحلقة الأسبوعية (D245): الحصة هي يوم نهاية الأسبوع المرصود وحده؛ وتأخّرها عن الرصد في weekly_overdue_days.
-- الحساب بمجموعات (join وgroup) لا باستعلام لكل يوم وحلقة: قيس 80 حلقة و1200 طالب لـ123 يوماً فكان 32 ثانية بالنمط الأول.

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
  return (
    with cc as (
      select ci.id, ci.name, ci.type, ci.recording_mode, ci.recording_mode_since, c.id as center_id, c.name as center
        from public.circles ci join public.centers c on c.id = ci.center_id
       where ci.active and c.active
         and (p_center is null or c.id = p_center)
         and (p_kind is null or ci.type = p_kind)
         and private.has_permission('stats.read', c.id, ci.type)),
    cal as (select gs::date as day from generate_series(v_from, v_to, interval '1 day') gs),
    -- من سُجِّل له شيء في اليوم (مميَّزون بالحلقة واليوم والطالب)
    rec as (
      select a.circle_id, a.work_date as day, a.student_id
        from public.student_attendance a join cc on cc.id = a.circle_id
       where a.work_date between v_from and v_to
      union
      select w.circle_id, w.work_date, w.student_id
        from public.student_work w join cc on cc.id = w.circle_id and cc.type = 'hifz'
       where w.work_date between v_from and v_to and w.voided_at is null
      union
      select k.circle_id, k.week_end, k.student_id
        from public.weekly_attendance k join cc on cc.id = k.circle_id
       where k.week_end between v_from and v_to),
    -- المنضمّون بحالة «مسجّل» في اليوم؛ ومن لا سجل حالة له فهو «مسجّل» دون استدعاء الدالة
    roster as (
      select cc.id as circle_id, cal.day, e.student_id
        from cc join public.enrollments e on e.circle_id = cc.id
        join cal on e.start_date <= cal.day and (e.end_date is null or e.end_date >= cal.day)
       where not exists (select 1 from public.enrollment_state_log l where l.enrollment_id = e.id)
          or private.enrollment_state_at(e.id, cal.day) = 'regular'),
    enrolled as (
      select u.circle_id, u.day, count(distinct u.student_id) as n
        from (select circle_id, day, student_id from roster union all select circle_id, day, student_id from rec) u
       group by u.circle_id, u.day),
    recorded as (select circle_id, day, count(*) as n from rec group by circle_id, day)
    select jsonb_build_object('from', v_from, 'to', v_to, 'circles', coalesce((
      select jsonb_agg(jsonb_build_object(
          'circle_id', cc.id, 'circle', cc.name, 'kind', cc.type, 'center_id', cc.center_id, 'center', cc.center,
          'weekly', cc.recording_mode = 'weekly',
          'weekly_overdue_days', case when cc.recording_mode = 'weekly' then (
              select nullif(greatest(private.center_today(cc.center_id)
                                     - coalesce(max(wa.week_end) + 7, cc.recording_mode_since, private.center_today(cc.center_id)), 0), 0)
                from public.weekly_attendance wa where wa.circle_id = cc.id) end,
          'days', d.days) order by cc.center, cc.name)
        from cc cross join lateral (
          select jsonb_agg(jsonb_build_object(
                   'day', cal.day, 'enrolled', coalesce(en.n, 0), 'recorded', coalesce(re.n, 0),
                   'no_session', coalesce(re.n, 0) = 0 and (cc.recording_mode = 'weekly' or not (
                       exists (select 1 from public.circle_schedule_slots sl
                                where sl.circle_id = cc.id and sl.weekday = extract(isodow from cal.day)::smallint
                                  and sl.valid_from <= cal.day and (sl.valid_to is null or sl.valid_to >= cal.day))
                       and not exists (select 1 from public.circle_cancellations cx where cx.circle_id = cc.id and cx.work_date = cal.day))))
                 order by cal.day) as days
            from cal
            left join enrolled en on en.circle_id = cc.id and en.day = cal.day
            left join recorded re on re.circle_id = cc.id and re.day = cal.day) d), '[]'::jsonb)));
end
$$;
revoke all on function private.circle_recording_report(date, date, uuid, text) from public, anon;
grant execute on function private.circle_recording_report(date, date, uuid, text) to authenticated;
create function public.circle_recording_report(p_from date default null, p_to date default null, p_center uuid default null, p_kind text default null)
returns jsonb language sql stable security invoker set search_path = ''
as $$ select private.circle_recording_report(p_from, p_to, p_center, p_kind) $$;
revoke all on function public.circle_recording_report(date, date, uuid, text) from public, anon;
grant execute on function public.circle_recording_report(date, date, uuid, text) to authenticated;
