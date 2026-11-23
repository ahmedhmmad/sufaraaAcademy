-- D158 (spec/65، المرحلة م-أ): دالتا قراءة لتطبيق المعلم بتصميم Figma الثاني. لا تغيّران قاعدة.
-- teacher_app_home: كل ما تعرضه رئيسية المعلم في الويب (D149، D151، D153) بطلب واحد، ومعه موعد الحلقة القادمة
--   بتوقيت المركز، وفرق توقيت المركز عن UTC، ومدخلات رسالة «الإنجاز اليومي» لكل حلقة (spec/64 §3).
-- teacher_app_students: طلاب حلقات المعلم ببطاقة التصميم: الجزء، وحفظ الشهر، والنشاط (D150)،
--   وخطة الشهر وإنجازها وتنبيهها (D147)، وحالة «إرسال لولي الأمر» (D157).

create function private.teacher_app_home() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := (select auth.uid());
  v_ids uuid[];
  v_home jsonb;
  v_date date;
  v_tz text;
  v_next jsonb;
  v_sum_ids uuid[];
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select coalesce(array_agg(distinct ct.circle_id), '{}') into v_ids
    from public.circle_teachers ct join public.circles c on c.id = ct.circle_id
   where ct.user_id = v_me and ct.valid_to is null and c.active;
  v_home := private.teacher_home(null);
  v_date := (v_home ->> 'date')::date;
  v_tz := coalesce((select ce.timezone from public.circles c join public.centers ce on ce.id = c.center_id
                     where c.id = any (v_ids) order by c.name limit 1), 'UTC');

  -- أقرب موعد ساري غير ملغى خلال 14 يوماً بتوقيت مركز كل حلقة (كـ lib/next-session.ts)؛ موعد اليوم يبقى حتى نهايته
  select jsonb_build_object('in_days', x.in_days, 'date', x.d, 'time', to_char(x.start_time, 'HH24:MI')) into v_next
    from (
      select g.n as in_days, (l.local_now::date + g.n) as d, sl.start_time
        from public.circle_schedule_slots sl
        join public.circles c on c.id = sl.circle_id
        join public.centers ce on ce.id = c.center_id
        cross join lateral (select (now() at time zone ce.timezone) as local_now) l
        cross join lateral generate_series(0, 14) g(n)
       where sl.circle_id = any (v_ids)
         and extract(isodow from (l.local_now::date + g.n)) = sl.weekday
         and (l.local_now::date + g.n) >= sl.valid_from and (sl.valid_to is null or (l.local_now::date + g.n) <= sl.valid_to)
         and not exists (select 1 from public.circle_cancellations x where x.circle_id = sl.circle_id and x.work_date = l.local_now::date + g.n)
         and (g.n > 0 or sl.start_time is null
              or l.local_now::time <= case when sl.end_time is null then sl.start_time when sl.end_time > sl.start_time then sl.end_time else time '23:59:59' end)
       order by 2, sl.start_time nulls last
       limit 1) x;

  -- رسالة «الإنجاز اليومي»: لحلقات اليوم، وإن لم تنعقد حلقة اليوم فلحلقاته كلها (كالويب)
  select coalesce(array_agg((c ->> 'id')::uuid), '{}') into v_sum_ids
    from jsonb_array_elements(v_home -> 'circles') c where (c ->> 'today')::boolean;
  if cardinality(v_sum_ids) = 0 then v_sum_ids := v_ids; end if;

  return jsonb_build_object(
    'home', v_home,
    'timezone', v_tz,
    'utc_offset_min', round(extract(epoch from ((now() at time zone v_tz) - (now() at time zone 'UTC'))) / 60),
    'next_session', v_next,
    'active_month', (private.teacher_students_overview(null) ->> 'active_month')::int,
    'plan', (select jsonb_build_object('done', coalesce(sum((s ->> 'done_quarters')::numeric), 0), 'target', coalesce(sum((s ->> 'plan_quarters')::numeric), 0))
               from jsonb_array_elements(private.teacher_plan_progress(null) -> 'students') s
              where coalesce((s ->> 'plan_quarters')::numeric, 0) > 0),
    'review', coalesce((select jsonb_agg(jsonb_build_object('student_id', a ->> 'student_id', 'name', a ->> 'name'))
                          from jsonb_array_elements(private.teacher_plan_alerts(null)) a where a ->> 'alert' is not null), '[]'),
    'summaries', coalesce((
      select jsonb_agg(jsonb_build_object(
          'circle', c.name, 'type', c.type, 'circle_gender', c.gender, 'center', ce.name,
          'enrolled', (select count(distinct e.student_id) from public.enrollments e where e.circle_id = c.id and e.status = 'active'),
          'present', (select count(*) from public.student_attendance a where a.circle_id = c.id and a.work_date = v_date and a.status in ('present', 'late')),
          'new_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.circle_id = c.id and w.work_date = v_date and w.voided_at is null and w.kind = 'new_memorization'), 0),
          'review_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.circle_id = c.id and w.work_date = v_date and w.voided_at is null and w.kind = 'review'), 0),
          'reading_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.circle_id = c.id and w.work_date = v_date and w.voided_at is null and w.kind = 'reading'), 0),
          'activities', coalesce((select jsonb_agg(ac.title order by ac.title) from public.circle_activities ac
                                   where ac.circle_id = c.id and ac.date = v_date and ac.kind <> 'honor' and ac.status in ('approved', 'done_teacher', 'done')), '[]'),
          'honors', coalesce((select jsonb_agg(jsonb_build_object('title', ac.title,
                                     'count', (select count(*) from public.activity_honorees h where h.activity_id = ac.id)) order by ac.title)
                                from public.circle_activities ac
                               where ac.circle_id = c.id and ac.date = v_date and ac.kind = 'honor' and ac.status in ('approved', 'done_teacher', 'done')), '[]'))
        order by c.name)
        from public.circles c join public.centers ce on ce.id = c.center_id
       where c.id = any (v_sum_ids)), '[]')
  );
end
$$;

create function private.teacher_app_students() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := (select auth.uid());
  v_alerts jsonb;
  v_plans jsonb;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  v_alerts := private.teacher_plan_alerts(null);
  v_plans := private.teacher_plan_progress(null) -> 'students';
  return coalesce((
    select jsonb_agg(x order by x ->> 'circle', x ->> 'name') from (
      select distinct on (s.id) jsonb_build_object(
          'student_id', s.id, 'name', p.full_name, 'gender', p.gender, 'status', s.status,
          'circle_id', c.id, 'circle', c.name, 'circle_type', c.type,
          'current_juz', sp.current_juz,
          'month_new_quarters', coalesce((select sum(w.quarters) from public.student_work w
                                  where w.student_id = s.id and w.kind = 'new_memorization' and w.voided_at is null
                                    and w.work_date >= t.m0 and w.work_date < t.m1), 0),
          'active_month', exists (select 1 from public.student_work w
                                   where w.student_id = s.id and w.circle_id = any (select ct2.circle_id from public.circle_teachers ct2 where ct2.user_id = v_me and ct2.valid_to is null)
                                     and w.kind in ('new_memorization', 'review', 'reading', 'tathbeet') and w.voided_at is null
                                     and w.work_date >= t.m0 and w.work_date < t.m1),
          'plan_quarters', (select (pl ->> 'plan_quarters')::numeric from jsonb_array_elements(v_plans) pl where pl ->> 'student_id' = s.id::text limit 1),
          'done_quarters', (select (pl ->> 'done_quarters')::numeric from jsonb_array_elements(v_plans) pl where pl ->> 'student_id' = s.id::text limit 1),
          'alert', (select a -> 'alert' from jsonb_array_elements(v_alerts) a where a ->> 'student_id' = s.id::text and a ->> 'alert' is not null limit 1),
          'guardian', private.guardian_monthly_status(s.id)) as x
        from public.circle_teachers ct
        join public.circles c on c.id = ct.circle_id and c.active
        join public.enrollments e on e.circle_id = c.id and e.status = 'active'
        join public.students s on s.id = e.student_id
        join public.profiles p on p.id = s.profile_id
        left join public.student_progress sp on sp.student_id = s.id
        cross join lateral (select private.center_today(c.center_id) as today) d0
        cross join lateral (select date_trunc('month', d0.today)::date as m0, (date_trunc('month', d0.today) + interval '1 month')::date as m1) t
       where ct.user_id = v_me and ct.valid_to is null
       order by s.id, c.name
    ) z), '[]'::jsonb);
end
$$;

revoke all on function private.teacher_app_home(), private.teacher_app_students() from public, anon;
grant execute on function private.teacher_app_home(), private.teacher_app_students() to authenticated;

create function public.teacher_app_home() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_app_home() $$;
create function public.teacher_app_students() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_app_students() $$;

revoke all on function public.teacher_app_home(), public.teacher_app_students() from public, anon;
grant execute on function public.teacher_app_home(), public.teacher_app_students() to authenticated;
