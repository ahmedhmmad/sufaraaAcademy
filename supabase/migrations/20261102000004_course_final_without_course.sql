-- D93 (إصلاح): اختبار «نهائي دورة» المنشأ على مستوى المركز بلا حلقة ليس له دورة مرتبطة، فكان الناجح فيه «غير مؤهَّل».
-- الأهلية تقبل الآن الدورة أو الاختبار نفسه؛ والشهادة مرة واحدة لكل طالب وكيان.

create or replace function private.certificate_eligibility(p_kind text, p_student uuid, p_related uuid, p_justification text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v jsonb; v_juz int;
begin
  if p_kind = 'course_completion' then
    select jsonb_build_object('related_type', case when e.id = p_related then 'exam' else 'course' end,
                              'course', coalesce(co.title, e.title), 'grade', x.grade, 'score', x.total) into v
      from public.exam_results x join public.exams e on e.id = x.exam_id left join public.courses co on co.id = e.course_id
     where (e.course_id = p_related or (e.id = p_related and e.course_id is null))
       and x.student_id = p_student and e.kind = 'course_final' and e.status = 'approved' and x.passed
     order by x.total desc limit 1;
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
    select jsonb_agg(q.x order by q.x ->> 'student') from (
      select distinct on (s.id, coalesce(e.course_id, e.id))
             jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', coalesce(e.course_id, e.id), 'related', coalesce(co.title, e.title), 'grade', x.grade, 'score', x.total) as x,
             s.id as sid, coalesce(e.course_id, e.id) as rid, s.home_center_id as cid
        from public.exam_results x join public.exams e on e.id = x.exam_id and e.status = 'approved' and e.kind = 'course_final'
        left join public.courses co on co.id = e.course_id
        join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
       where t.kind = 'course_completion' and x.passed
       order by s.id, coalesce(e.course_id, e.id), x.total desc) q
    where private.has_permission('certificates.request', q.cid)
      and not exists (select 1 from public.certificates c where c.student_id = q.sid and c.template_id = t.id
                        and c.related_entity_id = q.rid and c.status not in ('revoked', 'rejected'))), '[]'::jsonb)
    || coalesce((
    select jsonb_agg(jsonb_build_object('student_id', s.id, 'student', p.full_name, 'related_id', e.id, 'related', e.title, 'grade', x.grade, 'score', x.total) order by p.full_name)
      from public.exam_results x join public.exams e on e.id = x.exam_id and e.status = 'approved'
      join public.students s on s.id = x.student_id join public.profiles p on p.id = s.profile_id
     where x.passed and ((t.kind = 'juz_pass' and e.kind = 'juz_test')
        or (t.kind = 'khatm' and e.kind = 'khatm' and (select count(distinct juz) from public.student_juz_completions j where j.student_id = s.id) = 30))
       and private.has_permission('certificates.request', s.home_center_id)
       and not exists (select 1 from public.certificates c where c.student_id = s.id and c.template_id = t.id
                         and c.related_entity_id = e.id and c.status not in ('revoked', 'rejected'))), '[]'::jsonb);
end
$$;

create or replace function private.request_exam_certificates(p_exam uuid, p_students uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.exams;
  v_kind text;
  v_tpl uuid;
  v_sid uuid;
  v_rel uuid;
  v_made jsonb := '[]';
  v_c jsonb;
begin
  select * into e from public.exams where id = p_exam;
  if not found then perform private.raise_error('not_found'); end if;
  v_kind := case e.kind when 'juz_test' then 'juz_pass' when 'khatm' then 'khatm' when 'course_final' then 'course_completion' end;
  if v_kind is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_kind_no_certificate')); end if;
  select id into v_tpl from public.certificate_templates where kind = v_kind and active order by updated_at desc limit 1;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_certificate_template')); end if;
  v_rel := case when v_kind = 'course_completion' then coalesce(e.course_id, e.id) else e.id end;
  foreach v_sid in array coalesce(p_students, '{}') loop
    if exists (select 1 from public.certificates c where c.student_id = v_sid and c.template_id = v_tpl
                and c.related_entity_id = v_rel and c.status not in ('revoked', 'rejected')) then
      continue;
    end if;
    v_c := private.request_certificate(v_tpl, v_sid, v_rel, null, null);
    v_made := v_made || jsonb_build_array(v_c ->> 'id');
  end loop;
  return jsonb_build_object('requested', v_made);
end
$$;
