-- حالة الدورة: قائمة أو منتهية (قرار المالك 2026-12-22، spec/116).
-- المنتهية: عُقد لها اختبار نهائي، واعتُمد، وطُلبت شهادات كل الناجحين. مشتقة من السجلات ولا تُخزَّن.
-- القراءة فقط، والنطاق من circles.read كسياسة circles.
create function private.course_states() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return coalesce((
    with scope as materialized (
      select c.id, c.center_id, c.name, c.sub_code, c.group_note, c.capacity, c.active, c.archived_at is not null as archived, k.id as course_id
        from public.circles c left join public.courses k on k.circle_id = c.id
       where c.type = 'course' and c.deleted_at is null
         and ((select private.has_permission('circles.read', null)) or private.has_circle_perm('circles.read', c.id))
    ), finals as materialized (
      -- نهائي الدورة، واختبار البرنامج بلجنة إن كان لحلقة الدورة
      select s.id as circle_id, s.course_id, e.id as exam_id, e.status,
             coalesce(e.exam_date, (e.scheduled_at at time zone ce.timezone)::date, (e.approved_at at time zone ce.timezone)::date) as exam_date
        from scope s join public.exams e on e.circle_id = s.id or (e.course_id is not null and e.course_id = s.course_id)
        join public.centers ce on ce.id = e.center_id
       where e.kind in ('course_final', 'program_final') and e.status <> 'cancelled'
      union
      -- اختبار برنامج بلا حلقة: دورته هي التي تُنسب إليها شهادته (D265)
      select s.id, s.course_id, e.id, e.status, coalesce(e.exam_date, (e.approved_at at time zone ce.timezone)::date)
        from public.exams e join public.centers ce on ce.id = e.center_id
        join public.certificates c on c.related_entity_type = 'exam' and c.related_entity_id = e.id
        join scope s on s.id = private.certificate_circle(c.id)
       where e.kind = 'program_final' and e.circle_id is null and e.course_id is null and e.status <> 'cancelled'
    ), exam_sum as (
      select circle_id, bool_and(status = 'approved') as all_approved, bool_or(status = 'scored') as any_scored,
             max(exam_date) filter (where status = 'approved') as exam_date
        from finals group by circle_id
    ), grads as (
      -- رفض مشرف المركز لشهادة برنامج يعيد الطالب إلى الاختبار (D253)، فليس خريجاً
      select f.circle_id, r.student_id,
             bool_or(exists (select 1 from public.certificates c
                              where c.student_id = r.student_id and c.status <> 'pending_center'
                                and ((c.related_entity_type = 'exam' and c.related_entity_id = f.exam_id)
                                  or (c.related_entity_type = 'course' and c.related_entity_id = f.course_id)))) as requested
        from finals f join public.exam_results r on r.exam_id = f.exam_id
       where f.status = 'approved' and r.passed and not r.cert_rejected
       group by f.circle_id, r.student_id
    ), grad_sum as (
      select circle_id, count(*) as graduates, count(*) filter (where requested) as requested from grads group by circle_id
    ), calc as (
      select s.*, x.circle_id is not null as has_exam, x.any_scored, x.exam_date,
             coalesce(x.all_approved, false) as approved,
             coalesce(g.graduates, 0) as graduates, coalesce(g.requested, 0) as requested,
             coalesce(x.all_approved, false) and coalesce(g.graduates, 0) > 0 and g.graduates = g.requested as finished
        from scope s left join exam_sum x on x.circle_id = s.id left join grad_sum g on g.circle_id = s.id
    )
    select jsonb_agg(jsonb_build_object(
             'circle_id', c.id, 'center_id', c.center_id, 'name', c.name, 'sub_code', c.sub_code, 'group_note', c.group_note,
             'capacity', c.capacity, 'active', c.active, 'archived', c.archived,
             'state', case when c.finished then 'finished' when c.active then 'running' else 'stopped' end,
             -- ما بقي على الدورة القائمة لتُعدّ منتهية
             'stage', case when c.finished or not c.has_exam then null
                           when c.approved and c.graduates = 0 then 'no_graduates'
                           when c.approved then 'certificates'
                           when c.any_scored then 'approval'
                           else 'exam' end,
             'exam_date', c.exam_date, 'graduates', c.graduates, 'requested', c.requested,
             'enrolled', (select count(*) from public.enrollments en where en.circle_id = c.id and en.status = 'active'),
             'teacher', (select p.full_name from public.circle_teachers t join public.profiles p on p.id = t.user_id
                          where t.circle_id = c.id and t.kind = 'main' and t.valid_to is null order by t.valid_from desc limit 1))
           order by c.name)
      from calc c where c.finished or not c.archived), '[]'::jsonb);
end
$$;
revoke all on function private.course_states() from public, anon;
grant execute on function private.course_states() to authenticated;
create function public.course_states() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.course_states() $$;
revoke all on function public.course_states() from public, anon;
grant execute on function public.course_states() to authenticated;
