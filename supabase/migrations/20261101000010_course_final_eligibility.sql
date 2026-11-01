-- D92 (بطلب المالك، يعدّل BR-6.1 وD91): شهادة «إتمام دورة» لمن له نتيجة دورة معتمدة ناجحة (4C) **أو** اختبار «نهائي دورة»
-- معتمد وناجح للدورة نفسها. الكيان المرتبط هو الدورة في الحالتين، فالشهادة مرة واحدة لكل طالب ودورة.

create or replace function private.certificate_eligibility(p_kind text, p_student uuid, p_related uuid, p_justification text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v jsonb; v_juz int;
begin
  if p_kind = 'course_completion' then
    select jsonb_build_object('related_type', 'course', 'course', co.title, 'grade', r.grade, 'score', r.final_score) into v
      from public.course_results r join public.courses co on co.id = r.course_id
     where r.course_id = p_related and r.student_id = p_student and co.results_status = 'approved' and r.passed;
    -- D92: أو اختبار «نهائي دورة» معتمد وناجح للدورة نفسها
    if v is null then
      select jsonb_build_object('related_type', 'course', 'course', co.title, 'grade', x.grade, 'score', x.total) into v
        from public.exam_results x join public.exams e on e.id = x.exam_id join public.courses co on co.id = e.course_id
       where e.course_id = p_related and x.student_id = p_student and e.kind = 'course_final' and e.status = 'approved' and x.passed
       order by x.total desc limit 1;
    end if;
  elsif p_kind in ('juz_pass', 'khatm') then
    select jsonb_build_object('related_type', 'exam', 'exam', e.title, 'grade', x.grade, 'score', x.total,
                              'juz', (select a.juz from ref.ayahs a where a.idx = e.scope_start_idx)) into v
      from public.exam_results x join public.exams e on e.id = x.exam_id
     where x.exam_id = p_related and x.student_id = p_student and e.status = 'approved' and x.passed
       and e.kind = case p_kind when 'khatm' then 'khatm' else 'juz_test' end;
    if v is not null and p_kind = 'khatm' then
      select count(distinct juz) into v_juz from public.student_juz_completions where student_id = p_student;
      if v_juz < 30 then v := null; end if;
    end if;
  else
    if char_length(btrim(coalesce(p_justification, ''))) < 3 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('justification'), 'reason', 'justification_required'));
    end if;
    v := jsonb_build_object('related_type', null, 'reason', btrim(p_justification));
  end if;
  if v is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_eligible')); end if;
  return v;
end
$$;

create or replace function private.certificate_candidates(p_template uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare t public.certificate_templates;
begin
  select * into t from public.certificate_templates where id = p_template and active;
  if not found then perform private.raise_error('not_found'); end if;
  return coalesce((
    select jsonb_agg(x order by x ->> 'student') from (
      select jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', r.course_id, 'related', co.title, 'grade', r.grade, 'score', r.final_score) x,
             s.id sid, r.course_id rid, s.home_center_id cid
        from public.course_results r join public.courses co on co.id = r.course_id and co.results_status = 'approved'
        join public.students s on s.id = r.student_id join public.profiles p on p.id = s.profile_id
       where t.kind = 'course_completion' and r.passed
      union all
      -- D92: اختبار «نهائي دورة» معتمد وناجح، ما لم تكن للطالب نتيجة دورة معتمدة ناجحة (لا تكرار)
      select * from (
      -- طالب له أكثر من اختبار نهائي ناجح للدورة نفسها: مرة واحدة بأعلى درجة
      select distinct on (s.id, co.id)
             jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', co.id, 'related', co.title, 'grade', x.grade, 'score', x.total) as x,
             s.id as sid, co.id as rid, s.home_center_id as cid
        from public.exam_results x join public.exams e on e.id = x.exam_id and e.status = 'approved' and e.kind = 'course_final'
        join public.courses co on co.id = e.course_id
        join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
       where t.kind = 'course_completion' and x.passed
         and not exists (select 1 from public.course_results r2 join public.courses c2 on c2.id = r2.course_id and c2.results_status = 'approved'
                          where r2.course_id = co.id and r2.student_id = s.id and r2.passed)
       order by s.id, co.id, x.total desc) d
      union all
      select jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', e.id, 'related', e.title, 'grade', x.grade, 'score', x.total),
             s.id, e.id, s.home_center_id
        from public.exam_results x join public.exams e on e.id = x.exam_id and e.status = 'approved'
        join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
       where x.passed and ((t.kind = 'juz_pass' and e.kind = 'juz_test')
          or (t.kind = 'khatm' and e.kind = 'khatm' and (select count(distinct juz) from public.student_juz_completions j where j.student_id = s.id) = 30))
    ) q
    where private.has_permission(private.grant_permission_for(t.kind), q.cid)
      and not exists (select 1 from public.certificates c where c.student_id = q.sid and c.template_id = t.id
                        and c.related_entity_id = q.rid and c.status not in ('revoked', 'rejected'))), '[]'::jsonb);
end
$$;
