-- spec/123 (D285): خريجو الحلقة أو الدورة ومن خرج منها، وحالة الدورة (course_states) لصفحتها. قراءة فقط.
create function private.circle_graduates(p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
  v_course uuid;
  v_state jsonb;
  v_rows jsonb := '[]'::jsonb;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into c from public.circles where id = p_circle;
  if not found then return jsonb_build_object('state', null, 'rows', v_rows); end if;
  select k.id into v_course from public.courses k where k.circle_id = c.id;

  if c.type = 'course' then
    select x into v_state from jsonb_array_elements(private.course_states()) x where x ->> 'circle_id' = c.id::text;
  end if;

  -- أسماء الطلاب لمن يقرأ طلاب المركز أو يعلّم الحلقة؛ لا للطالب ولا لولي الأمر (نطاقهما أنفسهم)
  if private.has_circle_perm('students.read', c.id)
     and (private.has_permission_for((select auth.uid()), 'students.read', c.center_id, (select auth.jwt() ->> 'aal'), c.type)
          or private.teaches_circle_for((select auth.uid()), c.id)) then
    with finals as materialized (
      -- النهائيات المعتمدة نفسها التي تعدّها course_states
      select e.id, coalesce(e.exam_date, (e.scheduled_at at time zone ce.timezone)::date, (e.approved_at at time zone ce.timezone)::date) as exam_date, e.approved_at
        from public.exams e join public.centers ce on ce.id = e.center_id
       where e.kind in ('course_final', 'program_final') and e.status = 'approved'
         and (e.circle_id = c.id or (e.course_id is not null and e.course_id = v_course))
      union
      select e.id, coalesce(e.exam_date, (e.approved_at at time zone ce.timezone)::date), e.approved_at
        from public.exams e join public.centers ce on ce.id = e.center_id
        join public.certificates t on t.related_entity_type = 'exam' and t.related_entity_id = e.id
       where c.type = 'course' and e.kind = 'program_final' and e.circle_id is null and e.course_id is null and e.status = 'approved'
         and private.certificate_circle(t.id) = c.id
    ), passed as (
      select distinct on (r.student_id) r.student_id, f.id as exam_id, f.exam_date, r.total, r.grade
        from finals f join public.exam_results r on r.exam_id = f.id
       where r.passed and not r.cert_rejected
       order by r.student_id, f.approved_at desc nulls last
    ), sheet as (
      -- الناجح بكشف الدورة بلا اختبار في النظام
      select r.student_id, r.theory_mark, r.committee_grade, r.exam_date
        from public.course_results r join public.courses k on k.id = r.course_id
       where r.course_id = v_course and private.course_result_passed(r, k.pass_mark)
    ), last_en as (
      select distinct on (e.student_id) e.student_id, e.start_date, e.end_date, e.status
        from public.enrollments e where e.circle_id = c.id
       order by e.student_id, (e.status = 'active') desc, e.end_date desc nulls last, e.created_at desc
    ), people as (
      select student_id from passed union select student_id from sheet
      union select student_id from last_en where status <> 'active'
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'student_id', s.id, 'name', p.full_name, 'start_date', n.start_date, 'end_date', n.end_date,
             'outcome', case when x.student_id is not null or h.student_id is not null then 'passed'
                             when n.status = 'transferred' then 'transferred' else 'ended' end,
             'enrolled', coalesce(n.status = 'active', false),
             'mark', coalesce(x.total, h.theory_mark), 'grade', coalesce(x.grade, h.committee_grade),
             'exam_date', coalesce(x.exam_date, h.exam_date), 'certificate', ct.status)
             order by (x.student_id is null and h.student_id is null), p.full_name), '[]'::jsonb)
      into v_rows
      from people q
      join public.students s on s.id = q.student_id
      join public.profiles p on p.id = s.profile_id
      left join passed x on x.student_id = q.student_id
      left join sheet h on h.student_id = q.student_id
      left join last_en n on n.student_id = q.student_id
      left join lateral (
        select t.status from public.certificates t
         where t.student_id = q.student_id
           and ((t.related_entity_type = 'exam' and t.related_entity_id in (select f.id from finals f))
             or (t.related_entity_type = 'course' and t.related_entity_id = v_course))
         order by (t.status in ('rejected', 'revoked')), t.created_at desc limit 1) ct on true;
  end if;
  return jsonb_build_object('state', v_state, 'rows', v_rows);
end
$$;
revoke all on function private.circle_graduates(uuid) from public, anon;
grant execute on function private.circle_graduates(uuid) to authenticated;
create function public.circle_graduates(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.circle_graduates(p_circle) $$;
revoke all on function public.circle_graduates(uuid) from public, anon;
grant execute on function public.circle_graduates(uuid) to authenticated;
notify pgrst, 'reload schema';
