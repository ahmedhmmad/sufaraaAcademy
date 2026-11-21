-- D145 (spec/58، بطلب المالك 2026-11-21): بطاقات صفحة «طلابي» للمعلم: الإحصائيات والأوائل الأربعة لطلاب حلقاته الحالية وحدهم.
-- النشط هذا الشهر: من سُجّل له حفظ جديد في الشهر. والأكثر حضوراً: بعدد أيام الحضور (حاضر أو متأخر) في الشهر.
create function private.teacher_students_overview(p_month date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_ids uuid[];
  v_from date := date_trunc('month', coalesce(p_month, current_date))::date;
  v_to date := (date_trunc('month', coalesce(p_month, current_date)) + interval '1 month')::date;
  v_today date;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select coalesce(array_agg(distinct ct.circle_id), '{}') into v_ids
    from public.circle_teachers ct join public.circles c on c.id = ct.circle_id
   where ct.user_id = v_me and ct.valid_to is null and c.active;
  v_today := coalesce((select private.center_today(c.center_id) from public.circles c where c.id = any (v_ids) limit 1), current_date);
  return jsonb_build_object(
    'month', v_from,
    'total', (select count(distinct e.student_id) from public.enrollments e where e.circle_id = any (v_ids) and e.status = 'active'),
    'enrolled', (select count(distinct e.student_id) from public.enrollments e join public.students s on s.id = e.student_id
                  where e.circle_id = any (v_ids) and e.status = 'active' and s.status = 'active'),
    'present_today', (select count(distinct a.student_id) from public.student_attendance a
                       where a.circle_id = any (v_ids) and a.work_date = v_today and a.status in ('present', 'late')),
    'stopped', (select count(distinct s.id) from public.enrollments e join public.students s on s.id = e.student_id
                 where e.circle_id = any (v_ids) and s.status in ('suspended', 'left', 'expelled')),
    'active_month', (select count(distinct w.student_id) from public.student_work w
                      where w.circle_id = any (v_ids) and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= v_from and w.work_date < v_to),
    'top', jsonb_build_object(
      'new', private.teacher_top(v_ids, 'new_memorization', v_from, v_to),
      'tathbeet', private.teacher_top(v_ids, 'tathbeet', v_from, v_to),
      'review', private.teacher_top(v_ids, 'review', v_from, v_to),
      'attendance', (select jsonb_build_object('student_id', s.id, 'name', p.full_name, 'value', x.n)
                       from (select a.student_id, count(distinct a.work_date) n from public.student_attendance a
                              where a.circle_id = any (v_ids) and a.status in ('present', 'late') and a.work_date >= v_from and a.work_date < v_to
                              group by a.student_id order by n desc, a.student_id limit 1) x
                       join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id)
    )
  );
end
$$;

-- الأول في باب عمل (بالأرباع) بين طلاب الحلقات في الشهر
create function private.teacher_top(p_ids uuid[], p_kind text, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('student_id', s.id, 'name', p.full_name, 'value', x.q)
    from (select w.student_id, sum(w.quarters) q from public.student_work w
           where w.circle_id = any (p_ids) and w.kind = p_kind and w.voided_at is null and w.work_date >= p_from and w.work_date < p_to
           group by w.student_id order by q desc, w.student_id limit 1) x
    join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
$$;

revoke all on function private.teacher_students_overview(date), private.teacher_top(uuid[], text, date, date) from public, anon, authenticated;
grant execute on function private.teacher_students_overview(date) to authenticated;
create function public.teacher_students_overview(p_month date default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_students_overview(p_month) $$;
revoke all on function public.teacher_students_overview(date) from public, anon;
grant execute on function public.teacher_students_overview(date) to authenticated;
