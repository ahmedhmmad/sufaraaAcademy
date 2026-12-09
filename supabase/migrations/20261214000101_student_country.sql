-- بلد الطالب (طلب المالك 2026-12-09، D260): «غزة» افتراضياً لكل الطلاب، ويُعدَّل من كشف الدورة عند الخطأ، ويظهر في الشهادة «والمولود في …»
alter table public.students add column country text not null default 'غزة' check (char_length(btrim(country)) between 1 and 120);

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
  return v || coalesce((select jsonb_build_object('gender', p.gender, 'birth_place', s.birth_place, 'country', s.country)
                          from public.students s join public.profiles p on p.id = s.profile_id where s.id = p_student), '{}'::jsonb);
end
$$;

-- الطلبات التي لم تصدر بعد تأخذ البلد الآن؛ الصادرة لا تُمس
update public.certificates c set data_snapshot = c.data_snapshot || jsonb_build_object('country', s.country)
  from public.students s where s.id = c.student_id and c.status in ('pending_signatures', 'rendering');

create or replace function private.save_course_sheet(p_course uuid, p_rows jsonb, p_members jsonb, p_notes text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare it jsonb; v_student uuid; v_mark numeric; v_date date; v_today date; v_row int := 0; v_pos smallint := 0;
begin
  if not private.can_grade_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.write')); end if;
  if jsonb_typeof(coalesce(p_rows, '[]'::jsonb)) <> 'array' or jsonb_typeof(coalesce(p_members, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_rows, '[]'::jsonb)) > 5000 or jsonb_array_length(coalesce(p_members, '[]'::jsonb)) > 20 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows')));
  end if;
  select private.center_today(ci.center_id) into v_today
    from public.courses co join public.circles ci on ci.id = co.circle_id where co.id = p_course;
  begin
    for it in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
      v_row := v_row + 1;
      v_student := nullif(it ->> 'student_id', '')::uuid;
      if v_student is null or not exists (select 1 from private.course_students(p_course) s where s = v_student) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('student_id'), 'row', v_row, 'reason', 'student_not_in_course'));
      end if;
      v_mark := nullif(btrim(coalesce(it ->> 'theory_mark', '')), '')::numeric;
      if v_mark is not null and (v_mark < 0 or v_mark > 100) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('theory_mark'), 'row', v_row, 'reason', 'mark_out_of_range'));
      end if;
      v_date := case when v_mark is null then null
                     else coalesce(nullif(btrim(coalesce(it ->> 'exam_date', '')), '')::date, v_today) end;
      if v_date > v_today then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('exam_date'), 'row', v_row, 'reason', 'exam_date_future'));
      end if;
      insert into public.course_results (course_id, student_id, theory_mark, exam_date, committee_grade, notes)
      values (p_course, v_student, v_mark, v_date, nullif(btrim(coalesce(it ->> 'committee_grade', '')), ''), nullif(btrim(coalesce(it ->> 'notes', '')), ''))
      on conflict (course_id, student_id) do update
        set theory_mark = excluded.theory_mark, exam_date = excluded.exam_date,
            committee_grade = excluded.committee_grade, notes = excluded.notes,
            -- الدرجة نفسها تبقى منسوبة إلى الاختبار؛ تغييرها يجعلها درجة الكشف بدرجة نجاح الدورة
            source_exam_id = case when course_results.theory_mark is not distinct from excluded.theory_mark
                                       and course_results.exam_date is not distinct from excluded.exam_date
                                  then course_results.source_exam_id end,
            exam_passed = case when course_results.theory_mark is not distinct from excluded.theory_mark
                                    and course_results.exam_date is not distinct from excluded.exam_date
                               then course_results.exam_passed end;
      if it ? 'country' then
        update public.students set country = coalesce(nullif(btrim(coalesce(it ->> 'country', '')), ''), 'غزة') where id = v_student;
      end if;
      if it ? 'birth_place' then
        update public.students set birth_place = nullif(btrim(coalesce(it ->> 'birth_place', '')), '') where id = v_student;
      end if;
      perform private.apply_course_exam(p_course, v_student);
    end loop;
    delete from public.course_committee_members where course_id = p_course;
    for it in select * from jsonb_array_elements(coalesce(p_members, '[]'::jsonb)) loop
      v_pos := v_pos + 1;
      insert into public.course_committee_members (course_id, position, title, name) values (p_course, v_pos, btrim(it ->> 'title'), btrim(it ->> 'name'));
    end loop;
    update public.courses set committee_notes = nullif(btrim(coalesce(p_notes, '')), '') where id = p_course;
  exception when check_violation or not_null_violation or invalid_text_representation or numeric_value_out_of_range or invalid_datetime_format or datetime_field_overflow then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'row', v_row));
  end;
  return private.get_course_sheet(p_course);
end
$$;

create or replace function private.get_course_sheet(p_course uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare co public.courses; ci public.circles; v_center text;
begin
  if not private.course_staff_access(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.read')); end if;
  select * into co from public.courses where id = p_course;
  select * into ci from public.circles where id = co.circle_id;
  select name into v_center from public.centers where id = ci.center_id;
  return jsonb_build_object(
    'course', jsonb_build_object('id', co.id, 'circle_id', co.circle_id, 'title', co.title, 'start_date', co.start_date, 'end_date', co.end_date,
                                 'gender', ci.gender, 'committee_notes', co.committee_notes, 'stopped_at', co.stopped_at, 'pass_mark', co.pass_mark),
    'center', v_center,
    'director', (select jsonb_build_object('name', p.full_name, 'gender', p.gender)
                   from public.center_memberships m join public.profiles p on p.id = m.user_id
                  where m.center_id = ci.center_id and m.role = 'center_supervisor' and m.active
                  order by m.created_at limit 1),
    'teacher', (select jsonb_build_object('name', p.full_name, 'gender', p.gender)
                  from public.circle_teachers t join public.profiles p on p.id = t.user_id
                 where t.circle_id = co.circle_id and t.kind = 'main' and t.valid_to is null limit 1),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', st.id, 'name', p.full_name, 'birth_date', p.birth_date, 'birth_place', st.birth_place, 'country', st.country,
                            'phone', p.phone, 'theory_mark', r.theory_mark, 'committee_grade', r.committee_grade, 'notes', r.notes,
                            'exam_date', r.exam_date,
                            'passed', case when r.course_id is null then null else private.course_result_passed(r, co.pass_mark) end,
                            'source_exam_id', r.source_exam_id,
                            'enrolled', exists (select 1 from public.enrollments e where e.student_id = st.id and e.circle_id = co.circle_id and e.status = 'active'))
                            order by p.full_name)
                            from private.course_students(p_course) s(sid) join public.students st on st.id = s.sid
                            join public.profiles p on p.id = st.profile_id
                            left join public.course_results r on r.course_id = p_course and r.student_id = st.id), '[]'::jsonb),
    'committee', coalesce((select jsonb_agg(jsonb_build_object('title', m.title, 'name', m.name) order by m.position)
                             from public.course_committee_members m where m.course_id = p_course), '[]'::jsonb),
    'can', jsonb_build_object('grade', private.can_grade_course(p_course), 'reopen', private.has_permission('settings.manage', null)));
end
$$;

-- نص قالب «إتمام دورة»: يصير «والمولود في {country}» بدل مكان الميلاد، دون المساس بنص عدّله المالك
update public.certificate_templates
   set body = 'تشهد أكاديمية سفراء القرآن بأن {student_word} {student} و{born} في {country} قد {completed} دورة {course} في {center} وقد {passed} اختبار لجنة مختصة ثم {got} على تقدير {grade}.'
 where kind = 'course_completion' and active
   and body = 'تشهد أكاديمية سفراء القرآن بأن {student_word} {student} و{born} في {birth_place} قد {completed} دورة {course} في {center} وقد {passed} اختبار لجنة مختصة ثم {got} على تقدير {grade}.';
