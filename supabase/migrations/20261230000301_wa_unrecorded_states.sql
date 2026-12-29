-- «من لم يرصد» بالتفصيل (طلب المالك 2026-12-29، spec/131 §12): كل معلم في حالة واحدة، ومعه أيامه الفائتة وآخر دخول له.
-- تتغير أعمدة الدالتين فتُحذفان وتُنشآن، وتبقى wa_compose كما هي: تقرأ أعمدتها بأسمائها.
drop function private.wa_missed_teachers(int);
drop function private.wa_missed(int);

create function private.wa_missed(p_days int) returns table (
  circle_id uuid, type text, label text, center_id uuid, center text, teacher_id uuid, missed int, sessions int, overdue int, no_schedule boolean,
  missed_days date[], last_week date, teacher_recorded boolean)
language sql stable security definer set search_path = ''
as $$
  with cc as materialized (
    select ci.id, ci.type, private.wa_circle_label(ci.type, ci.name, ci.group_note) as label, ci.recording_mode, ci.recording_mode_since,
           c.id as center_id, c.name as center, private.center_today(c.id) as today, t.user_id as teacher_id, t.valid_from as teacher_from
      from public.circles ci join public.centers c on c.id = ci.center_id
      left join lateral (select x.user_id, x.valid_from from public.circle_teachers x join public.profiles p on p.id = x.user_id and p.active and p.archived_at is null
                          where x.circle_id = ci.id and x.kind = 'main' and x.valid_to is null limit 1) t on true
     where ci.active and c.active and ci.deleted_at is null and ci.archived_at is null
       and c.id = any ((select private.wa_centers())::uuid[])
       and ci.id not in (select private.finished_course_ids())),
  cal as (
    select cc.id, gs::date as day from cc,
           generate_series(greatest(cc.today - p_days, cc.teacher_from, cc.recording_mode_since)::timestamp, (cc.today - 1)::timestamp, interval '1 day') gs
     where cc.recording_mode is distinct from 'weekly'),
  rec as (
    select a.circle_id, a.work_date as day from public.student_attendance a join cc on cc.id = a.circle_id
     where a.work_date between cc.today - p_days and cc.today - 1
    union
    select w.circle_id, w.work_date from public.student_work w join cc on cc.id = w.circle_id and cc.type = 'hifz'
     where w.work_date between cc.today - p_days and cc.today - 1 and w.voided_at is null
    union
    select k.circle_id, k.week_end from public.weekly_attendance k join cc on cc.id = k.circle_id
     where k.week_end between cc.today - p_days and cc.today - 1),
  roster as (
    select distinct cal.id, cal.day from cal join public.enrollments e on e.circle_id = cal.id
       and e.start_date <= cal.day and (e.end_date is null or e.end_date >= cal.day)
     where not exists (select 1 from public.enrollment_state_log l where l.enrollment_id = e.id)
        or private.enrollment_state_at(e.id, cal.day) = 'regular'),
  daily as (
    select cal.id, count(*) filter (where r.day is null)::int as missed, count(*)::int as sessions,
           array_agg(cal.day order by cal.day) filter (where r.day is null) as missed_days
      from cal left join rec r on r.circle_id = cal.id and r.day = cal.day
     where r.day is not null
        or (exists (select 1 from roster ro where ro.id = cal.id and ro.day = cal.day)
            and exists (select 1 from public.circle_schedule_slots sl
                         where sl.circle_id = cal.id and sl.weekday = extract(isodow from cal.day)::smallint
                           and sl.valid_from <= cal.day and (sl.valid_to is null or sl.valid_to >= cal.day))
            and not exists (select 1 from public.circle_cancellations cx where cx.circle_id = cal.id and cx.work_date = cal.day))
     group by cal.id),
  now_enrolled as (
    select cc.id, min(e.start_date) as since from cc join public.enrollments e on e.circle_id = cc.id
       and e.start_date <= cc.today and (e.end_date is null or e.end_date >= cc.today)
     where not exists (select 1 from public.enrollment_state_log l where l.enrollment_id = e.id)
        or private.enrollment_state_at(e.id, cc.today) = 'regular'
     group by cc.id),
  weekly as materialized (
    select cc.id, greatest(cc.today - greatest((select max(wa.week_end) from public.weekly_attendance wa where wa.circle_id = cc.id) + 7,
                                                        case when not exists (select 1 from public.weekly_attendance wa where wa.circle_id = cc.id)
                                                             then greatest(cc.recording_mode_since, n.since) + 7 end, cc.teacher_from), 0) as overdue
      from cc join now_enrolled n on n.id = cc.id where cc.recording_mode = 'weekly'),
  weeks as materialized (
    select k.circle_id, max(k.week_end) as last_week from public.weekly_attendance k join cc on cc.id = k.circle_id group by k.circle_id),
  x as (
    select cc.*, d.missed_days, wk.last_week,
           -- رصد المعلم في الفترة في أي حلقة له، ولو كانت بلا تقصير فلا تظهر في القائمة
           bool_or(coalesce(d.sessions - d.missed, 0) > 0 or coalesce(wk.last_week >= cc.today - p_days, false)) over (partition by cc.teacher_id) as teacher_recorded, coalesce(d.missed, 0) as missed, coalesce(d.sessions, 0) as sessions, coalesce(w.overdue, 0) as overdue,
           cc.recording_mode is distinct from 'weekly' and d.id is null
             and not exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = cc.id and (sl.valid_to is null or sl.valid_to >= cc.today)) as no_schedule
      from cc join now_enrolled n on n.id = cc.id left join daily d on d.id = cc.id left join weekly w on w.id = cc.id
      left join weeks wk on wk.circle_id = cc.id)
  select x.id, x.type, x.label, x.center_id, x.center, x.teacher_id, x.missed, x.sessions, x.overdue, x.no_schedule, x.missed_days, x.last_week, x.teacher_recorded
    from x where x.missed > 0 or x.overdue > 0 or x.no_schedule
$$;

create function private.wa_day(d date) returns text
language sql immutable set search_path = ''
as $$ select (array['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'])[extract(isodow from d)::int] || ' ' || to_char(d, 'DD/MM') $$;

-- صف لكل معلم بكل حلقاته، وبيانها جاهز للقائمة وللرسالة. والحالة مما رصده:
-- none: فاتته حصص ولم يرصد شيئاً | partial: رصد بعضاً وترك بعضاً | weekly: المتأخر عنده أسبوعي وحده | no_schedule: لا رصد ولا أيام في الجدول، فلا يُعرف ما فاته
create function private.wa_missed_teachers(p_days int) returns table (user_id uuid, circles text, details text, centers text[], kinds text[], state text)
language sql stable security definer set search_path = ''
as $$
  select m.teacher_id, string_agg(m.label, ' و' order by m.label),
         string_agg(m.label || ': ' || case
             when m.no_schedule then 'لم يُسجَّل فيها شيء في هذه الفترة، ولا أيام لها في الجدول'
             when m.overdue > 0 then 'تأخر رصد الأسبوع ' || private.wa_count_ar(m.overdue, 'يوماً واحداً', 'يومين', 'أيام', 'يوماً')
               || coalesce('، وآخر أسبوع رُصد ينتهي ' || private.wa_day(m.last_week), '، ولم يُرصد أي أسبوع بعد')
             else private.wa_count_ar(m.missed, 'حصة واحدة', 'حصتان', 'حصص', 'حصة') || ' لم تُرصد'
               || case when m.missed = m.sessions then case when m.sessions > 1 then '، وهي كل حصص الفترة' else '' end
                       else ' من أصل ' || m.sessions end
               || case when m.missed < m.sessions and m.missed <= 7 then ' (' || (select string_agg(private.wa_day(d), '، ' order by d) from unnest(m.missed_days) d) || ')' else '' end
             end, E'\n' order by m.label),
         array_agg(distinct m.center), array_agg(distinct m.type),
         case when bool_and(m.no_schedule) then 'no_schedule'
              when not bool_or(m.missed > 0) then 'weekly'
              when bool_or(m.teacher_recorded) then 'partial' else 'none' end
    from private.wa_missed(p_days) m where m.teacher_id is not null
   group by m.teacher_id
$$;

create or replace function private.wa_unrecorded(p_days int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.wa_centers();
  if p_days is null or p_days not in (7, 14, 30) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  return jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
          'user_id', t.user_id, 'name', private.wa_named(p.full_name, p.honorific), 'details', t.details, 'centers', t.centers, 'kinds', t.kinds,
          -- من لا دخول له ولا عمل باسمه قط حالته «لم يدخل» قبل غيرها
          'state', case when s.at is null then 'never' else t.state end, 'last_seen', s.at,
          'has_phone', private.recipient_wa_phone(p.id) is not null,
          'reminded_at', (select max(m.created_at) from public.wa_messages m join public.wa_campaigns c on c.id = m.campaign_id
                           where m.user_id = p.id and c.audience = 'unrecorded' and m.created_at > now() - interval '30 days'
                             and m.status not in ('failed', 'rejected', 'nophone', 'cancelled'))) order by p.full_name)
        from private.wa_missed_teachers(p_days) t join public.profiles p on p.id = t.user_id
        cross join lateral (select greatest((select max(a.at) from audit.audit_log a where a.actor_id = p.id),
                                            (select u.last_sign_in_at from auth.users u where u.id = p.id)) as at) s), '[]'::jsonb),
    'no_teacher', coalesce((select jsonb_agg(m.label || ' (' || m.center || ')' order by m.label) from private.wa_missed(p_days) m where m.teacher_id is null), '[]'::jsonb));
end
$$;

revoke all on function private.wa_missed(int), private.wa_missed_teachers(int), private.wa_day(date) from public, anon, authenticated;
notify pgrst, 'reload schema';
