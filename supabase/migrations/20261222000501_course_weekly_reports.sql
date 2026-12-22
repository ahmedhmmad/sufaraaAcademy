-- spec/115 المرحلة 3: من يقرأ الحضور اليومي يجمع معه الحضور الأسبوعي (بنود D245 المؤجلة)، مؤرخاً بنهاية أسبوعه،
-- والتقرير الشهري للدورة يحمل دروس أسابيعها وسورتها. استبدال في نص الدالة القائم (كما في D245)، ويتوقف إن تغيّر الموضع.
do $patch$
declare
  v_def text;
  v_fn text;
  r record;
begin
  -- كل استبدالات الدالة تُجمع ثم تُنفَّذ مرة واحدة
  for r in select * from (values
    ('public.student_attendance_report(uuid, uuid, text, date, date)',
     $t$count(a.*) filter (where a.status = 'present') as present,$t$,
     $t$count(a.*) filter (where a.status = 'present') + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = s.student_id and wa.circle_id = s.circle_id and wa.week_end between p_from and p_to) as present,$t$),
    ('public.student_attendance_report(uuid, uuid, text, date, date)',
     $t$count(a.*) filter (where a.status = 'absent') as absent,$t$,
     $t$count(a.*) filter (where a.status = 'absent') + (select coalesce(sum(wa.days_absent), 0) from public.weekly_attendance wa where wa.student_id = s.student_id and wa.circle_id = s.circle_id and wa.week_end between p_from and p_to) as absent,$t$),
    ('public.student_attendance_report(uuid, uuid, text, date, date)',
     $t$max(a.work_date) filter (where a.status = 'absent') as last_absent$t$,
     $t$greatest(max(a.work_date) filter (where a.status = 'absent'), (select max(wa.week_end) from public.weekly_attendance wa where wa.student_id = s.student_id and wa.circle_id = s.circle_id and wa.week_end between p_from and p_to and wa.days_absent > 0)) as last_absent$t$),
    ('public.student_attendance_report(uuid, uuid, text, date, date)',
     $t$from att group by work_date) d)$t$,
     $t$from (select att.work_date, att.status from att
                         union all
                         select wa.week_end, x.st from public.weekly_attendance wa join scope s on s.student_id = wa.student_id and s.circle_id = wa.circle_id
                           cross join lateral (select 'present' as st from generate_series(1, wa.days_present) union all select 'absent' from generate_series(1, wa.days_absent)) x
                          where wa.week_end between p_from and p_to) u group by work_date) d)$t$),
    ('private.get_student_attendance_summary(uuid)',
     $t$count(*) filter (where status = 'present'),$t$,
     $t$count(*) filter (where status = 'present') + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = p_student and wa.week_end > v_today - 30),$t$),
    ('private.get_student_attendance_summary(uuid)',
     $t$count(*) filter (where status = 'absent'),$t$,
     $t$count(*) filter (where status = 'absent') + (select coalesce(sum(wa.days_absent), 0) from public.weekly_attendance wa where wa.student_id = p_student and wa.week_end > v_today - 30),$t$),
    ('private.center_overview(date, date)',
     $t$'att_total', a.total, 'att_present', a.present,$t$,
     $t$'att_total', a.total + (select coalesce(sum(wa.days_present + wa.days_absent), 0) from public.weekly_attendance wa where wa.center_id = c.id and wa.week_end between v_from and v_to), 'att_present', a.present + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.center_id = c.id and wa.week_end between v_from and v_to),$t$),
    ('private.stats_metrics(date, date, uuid)',
     $t$'att_base', coalesce(a.base, 0), 'att_present', coalesce(a.present, 0),$t$,
     $t$'att_base', coalesce(a.base, 0) + (select coalesce(sum(wa.days_present + wa.days_absent), 0) from public.weekly_attendance wa where wa.circle_id = ci.id and wa.week_end between v_from and v_to), 'att_present', coalesce(a.present, 0) + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.circle_id = ci.id and wa.week_end between v_from and v_to),$t$),
    ('private.circle_achievement(uuid)',
     $t$  v_rate := case when v_att_total > 0$t$,
     $t$  select v_att_total + coalesce(sum(wa.days_present + wa.days_absent), 0), v_att_ok + coalesce(sum(wa.days_present), 0) into v_att_total, v_att_ok
  from public.weekly_attendance wa where wa.circle_id = c.id and wa.week_end between v_from and v_today;
  v_rate := case when v_att_total > 0$t$),
    ('private.teacher_students_overview(date)',
     $t$from (select a.student_id, count(distinct a.work_date) n from public.student_attendance a$t$,
     $t$from (select u.student_id, sum(u.n)::int as n from (
                              select wa.student_id, sum(wa.days_present) as n from public.weekly_attendance wa
                               where wa.circle_id = any (v_ids) and wa.days_present > 0 and wa.week_end >= v_from and wa.week_end < v_to group by wa.student_id
                              union all
                              select a.student_id, count(distinct a.work_date) n from public.student_attendance a$t$),
    ('private.teacher_students_overview(date)',
     $t$group by a.student_id order by n desc, a.student_id limit 1) x$t$,
     $t$group by a.student_id) u group by u.student_id order by n desc, u.student_id limit 1) x$t$),
    ('private.get_circle_month_export(uuid, date)',
     $t$from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_to),
    'time'$t$,
     $t$from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_to)
      + (select coalesce(sum(w.sessions_count), 0) from public.course_week_records w where w.circle_id = c.id and w.week_end between v_from and v_to),
    -- spec/115: أسابيع الدورة المنتهية في الشهر
    'weeks', (select coalesce(jsonb_agg(jsonb_build_object('start', w.week_start, 'end', w.week_end, 'lessons', w.lessons, 'sessions_count', w.sessions_count,
                                 'surah', (select s.name_ar from ref.surahs s where s.number = w.current_surah)) order by w.week_end), '[]')
                from public.course_week_records w where w.circle_id = c.id and w.week_end between v_from and v_to),
    'time'$t$),
    ('private.get_circle_month_export(uuid, date)',
     $t$'current_surah', (select rr.current_surah from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),$t$,
     $t$'current_surah', coalesce((select nullif(btrim(rr.current_surah), '') from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),
                                    (select rs.name_ar from public.course_week_records w join ref.surahs rs on rs.number = w.current_surah
                                      where w.circle_id = c.id and w.week_end between v_from and v_to order by w.week_end desc limit 1)),$t$),
    ('private.get_monthly_report(uuid)',
     $t$where a.circle_id = r.circle_id and a.work_date >= r.period and a.work_date < (r.period + interval '1 month')::date),$t$,
     $t$where a.circle_id = r.circle_id and a.work_date >= r.period and a.work_date < (r.period + interval '1 month')::date)
      + (select coalesce(sum(w.sessions_count), 0) from public.course_week_records w where w.circle_id = r.circle_id and w.week_end >= r.period and w.week_end < (r.period + interval '1 month')::date),$t$),
    ('private.guardian_wa_payload(uuid)',
     $t$    'work_date', q.work_date,$t$,
     $t$    'work_date', q.work_date,
    -- spec/115: أسبوع الدورة المنتهي بتاريخ الرسالة
    'week', (select jsonb_build_object('start', wa.week_start, 'end', wa.week_end, 'days_present', wa.days_present, 'days_absent', wa.days_absent, 'note', wa.note,
                      'lessons', w.lessons, 'surah', (select rs.name_ar from ref.surahs rs where rs.number = w.current_surah))
               from public.weekly_attendance wa left join public.course_week_records w on w.circle_id = wa.circle_id and w.week_end = wa.week_end
              where c.type = 'course' and wa.student_id = q.student_id and wa.circle_id = q.circle_id and wa.week_end = q.work_date),$t$),
    ('private.guardian_wa_payload(uuid)',
     $t$'attendance', (select jsonb_build_object('present', count(*) filter (where a.status = 'present'),$t$,
     $t$'attendance', (select jsonb_build_object('present', count(*) filter (where a.status = 'present') + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = q.student_id and wa.week_end >= date_trunc('month', q.work_date)::date and wa.week_end <= q.work_date),$t$),
    ('private.guardian_wa_payload(uuid)',
     $t$'absent', count(*) filter (where a.status = 'absent'), 'excused'$t$,
     $t$'absent', count(*) filter (where a.status = 'absent') + (select coalesce(sum(wa.days_absent), 0) from public.weekly_attendance wa where wa.student_id = q.student_id and wa.week_end >= date_trunc('month', q.work_date)::date and wa.week_end <= q.work_date), 'excused'$t$),
    ('private.guardian_wa_payload(uuid)',
     $t$'present_days', (select count(distinct a.work_date)$t$,
     $t$'present_days', (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = q.student_id and wa.circle_id = q.circle_id and wa.week_end >= date_trunc('month', q.work_date)::date and wa.week_end <= q.work_date) + (select count(distinct a.work_date)$t$),
    ('private.guardian_wa_payload(uuid)',
     $t$'recorded_days', (select count(distinct a.work_date)$t$,
     $t$'recorded_days', (select coalesce(sum(x.n), 0) from (select max(wa.days_present + wa.days_absent) as n from public.weekly_attendance wa where wa.circle_id = q.circle_id and wa.week_end >= date_trunc('month', q.work_date)::date and wa.week_end <= q.work_date group by wa.week_end) x) + (select count(distinct a.work_date)$t$),
    ('private.guardian_monthly_auto_enqueue()',
     $t$     and (exists (select 1 from public.student_attendance a where a.student_id = e.student_id$t$,
     $t$     and (exists (select 1 from public.weekly_attendance wa where wa.student_id = e.student_id
                    and wa.week_end between date_trunc('month', e.month_end)::date and e.month_end)
          or exists (select 1 from public.student_attendance a where a.student_id = e.student_id$t$),
    ('private.delete_circle(uuid, boolean)',
     $t$     or exists (select 1 from public.student_attendance where circle_id = p_circle)
$t$,
     $t$     or exists (select 1 from public.student_attendance where circle_id = p_circle)
     or exists (select 1 from public.weekly_attendance where circle_id = p_circle)
$t$),
    ('private.delete_circle(uuid, boolean)',
     $t$    delete from public.student_attendance where circle_id = p_circle;$t$,
     $t$    delete from public.student_attendance where circle_id = p_circle;
    delete from public.weekly_attendance where circle_id = p_circle;
    delete from public.course_week_records where circle_id = p_circle;$t$),
    ('private.deleted_circles()',
     $t$'attendance', (select count(*) from public.student_attendance a where a.circle_id = c.id),$t$,
     $t$'attendance', (select count(*) from public.student_attendance a where a.circle_id = c.id) + (select count(*) from public.weekly_attendance wa where wa.circle_id = c.id),$t$),
    ('private.student_erase_preview(uuid)',
     $t$'attendance', (select count(*) from public.student_attendance where student_id = s.id),$t$,
     $t$'attendance', (select count(*) from public.student_attendance where student_id = s.id) + (select count(*) from public.weekly_attendance where student_id = s.id),$t$),
    ('private.get_leaderboard' || (select substr(p.oid::regprocedure::text, strpos(p.oid::regprocedure::text, '(')) from pg_proc p where p.proname = 'get_leaderboard' and p.pronamespace = 'private'::regnamespace),
     $t$(select count(*) as days from public.student_attendance sa$t$,
     $t$(select count(*) + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = s.id and wa.week_end between v_from and v_to) as days from public.student_attendance sa$t$),
    ('private.student_month_score(uuid, date, date, jsonb)',
     $t$+ (select count(*) from public.student_attendance sa where$t$,
     $t$+ (select count(*) + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = p_student and wa.week_end between p_from and p_to) from public.student_attendance sa where$t$)
  ) t(fn, old, new) order by fn loop
    if v_fn is distinct from r.fn then
      if v_fn is not null then execute v_def; end if;
      v_fn := r.fn;
      v_def := pg_get_functiondef(r.fn::regprocedure);
    end if;
    if (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old) <> 1 then
      raise exception 'spec/115: موضع الاستبدال في % غير متوقع: %', r.fn, r.old;
    end if;
    v_def := replace(v_def, r.old, r.new);
  end loop;
  execute v_def;
end
$patch$;

-- قراءة الحضور الأسبوعي بفحص الصلاحية العامة مرة واحدة للاستعلام (كما في student_attendance، 20261212000801)
alter policy weekly_attendance_read on public.weekly_attendance using (
  (student_id is not null and (select private.has_permission('attendance.read', null)))
  or case when (select private.has_dept_role(auth.uid()))
    then student_id in (select private.department_student_ids('attendance.read'))
    else private.has_student_perm('attendance.read', student_id) end
  or private.has_circle_perm('recitation.write', circle_id)
);
