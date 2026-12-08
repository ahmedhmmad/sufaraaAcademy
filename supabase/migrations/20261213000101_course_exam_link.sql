-- spec/109 (يعدّل D48): اعتماد اختبار «نهائي دورة» (course_final) المرتبط بدورة يكتب درجته في كشف الدورة ويطبّق D250:
-- الناجح (بحكم قالب الاختبار، exam_results.passed) يُنهى تسجيله في الدورة بتاريخ الاختبار، والراسب يبقى.
-- إعادة فتح الاختبار المعتمد تعكس ذلك: تُعاد التسجيلات وتُمسح درجاته من الكشف ما لم تُعدَّل بعده. آخر اختبار معتمد هو النافذ.

alter table public.course_results
  add column source_exam_id uuid references public.exams (id) on delete set null,
  add column exam_passed boolean;

-- النجاح: حكم اللجنة إن جاءت الدرجة من اختبار، وإلا درجة نجاح الدورة (D250)
create function private.course_result_passed(r public.course_results, p_pass_mark numeric) returns boolean
language sql immutable set search_path = ''
as $$
  select case when r.theory_mark is null then null
              when r.source_exam_id is not null and r.exam_passed is not null then r.exam_passed
              else r.theory_mark >= p_pass_mark end
$$;

-- p_trusted: من اعتماد الاختبار أو إعادة فتحه (صلاحيتهما تكفي لإعادة التسجيل)، لا من الكشف
create function private.apply_course_exam(p_course uuid, p_student uuid, p_trusted boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare co public.courses; r public.course_results; e public.enrollments; v_passed boolean;
begin
  select * into co from public.courses where id = p_course;
  select * into r from public.course_results where course_id = p_course and student_id = p_student for update;
  if not found then return; end if;
  v_passed := coalesce(private.course_result_passed(r, co.pass_mark), false);

  if v_passed then
    select * into e from public.enrollments where student_id = p_student and circle_id = co.circle_id and status = 'active' for update;
    if found then
      update public.enrollments set status = 'ended', end_date = greatest(start_date, r.exam_date) where id = e.id;
      update public.course_results set passed_enrollment_id = e.id where course_id = p_course and student_id = p_student;
      insert into public.enrollment_state_log (enrollment_id, student_id, circle_id, center_id, from_state, to_state, source, reason, indicator, changed_by)
      values (e.id, e.student_id, e.circle_id, e.center_id, private.state_label(e.attendance_state, e.pause_reason), 'انتهى التسجيل', 'exam',
              case when r.source_exam_id is not null then 'أنهى الدورة بنجاح (اختبار اللجنة)' else 'أنهى الدورة بنجاح' end,
              jsonb_build_object('mark', r.theory_mark, 'pass_mark', co.pass_mark, 'exam_date', r.exam_date, 'exam_id', r.source_exam_id), (select auth.uid()));
    end if;
  elsif r.passed_enrollment_id is not null then
    if not p_trusted and not private.has_permission('settings.manage', null) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage', 'reason', 'reopen_passed_student'));
    end if;
    select * into e from public.enrollments where id = r.passed_enrollment_id for update;
    if e.status = 'ended' and not exists (select 1 from public.enrollments x where x.student_id = e.student_id and x.circle_id = e.circle_id and x.status = 'active') then
      update public.enrollments set status = 'active', end_date = null where id = e.id;
      insert into public.enrollment_state_log (enrollment_id, student_id, circle_id, center_id, from_state, to_state, source, reason, changed_by)
      values (e.id, e.student_id, e.circle_id, e.center_id, 'انتهى التسجيل', private.state_label(e.attendance_state, e.pause_reason), 'exam',
              case when p_trusted then 'إعادة فتح اختبار اللجنة' else 'تصحيح الدرجة إلى رسوب' end, (select auth.uid()));
    end if;
    update public.course_results set passed_enrollment_id = null where course_id = p_course and student_id = p_student;
  end if;
end
$$;

create or replace function private.apply_course_exam(p_course uuid, p_student uuid) returns void
language sql security definer set search_path = ''
as $$ select private.apply_course_exam(p_course, p_student, false) $$;

-- بعد اعتماد اختبار «نهائي دورة»: الدرجة في الكشف ثم أثر D250
create function private.apply_course_final(p_exam uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare e public.exams; v_date date; x record;
begin
  select * into e from public.exams where id = p_exam;
  if e.kind <> 'course_final' or e.course_id is null then return; end if;
  v_date := coalesce((e.scheduled_at at time zone (select c.timezone from public.centers c where c.id = e.center_id))::date,
                     private.center_today(e.center_id));
  for x in select r.student_id, r.total, r.passed from public.exam_results r
            where r.exam_id = e.id and r.student_id in (select s from private.course_students(e.course_id) s) loop
    insert into public.course_results (course_id, student_id, theory_mark, exam_date, source_exam_id, exam_passed)
    values (e.course_id, x.student_id, x.total, v_date, e.id, x.passed)
    on conflict (course_id, student_id) do update
      set theory_mark = excluded.theory_mark, exam_date = excluded.exam_date,
          source_exam_id = excluded.source_exam_id, exam_passed = excluded.exam_passed;
    perform private.apply_course_exam(e.course_id, x.student_id, true);
  end loop;
end
$$;

-- إعادة فتح الاختبار: تُمسح درجاته التي لم تُعدَّل بعده، وتُعاد تسجيلات من أنهاهم
create function private.revert_course_final(p_exam uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare e public.exams; x record;
begin
  select * into e from public.exams where id = p_exam;
  if e.kind <> 'course_final' or e.course_id is null then return; end if;
  for x in select student_id from public.course_results where course_id = e.course_id and source_exam_id = e.id loop
    update public.course_results set theory_mark = null, exam_date = null, source_exam_id = null, exam_passed = null
     where course_id = e.course_id and student_id = x.student_id;
    perform private.apply_course_exam(e.course_id, x.student_id, true);
  end loop;
end
$$;
revoke all on function private.course_result_passed(public.course_results, numeric), private.apply_course_exam(uuid, uuid, boolean),
  private.apply_course_final(uuid), private.revert_course_final(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- الربط بالاعتماد وإعادة الفتح
create or replace function private.approve_exam(p_exam uuid, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('exams.approve', e.center_id, private.exam_qualifier(e.kind));
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'scored' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_scored'));
  end if;
  if exists (select 1 from public.exam_candidates c where c.exam_id = e.id
             and not exists (select 1 from public.exam_results r where r.exam_id = e.id and r.student_id = c.student_id)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'results_incomplete'));
  end if;
  update public.exams set status = 'approved', approved_by = v_actor, approved_at = now() where id = e.id returning * into e;
  perform private.apply_course_final(e.id);
  return to_jsonb(e);
end
$$;

create or replace function private.reopen_exam(p_exam uuid, p_reason text, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.exams;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('exams.reopen', e.center_id, private.exam_qualifier(e.kind));
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'approved' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_approved'));
  end if;
  if p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  insert into public.exam_reopen_log (exam_id, center_id, reason, by_user) values (e.id, e.center_id, btrim(p_reason), (select auth.uid()));
  update public.exams set status = 'reopened', approved_by = null, approved_at = null where id = e.id returning * into e;
  perform private.revert_course_final(e.id);
  return to_jsonb(e);
end
$$;

-- ---------------------------------------------------------------- الكشف: التعديل اليدوي يفصل الدرجة عن الاختبار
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

-- ---------------------------------------------------------------- عرض الكشف: النجاح بحكم المصدر، ورابط الاختبار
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
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', st.id, 'name', p.full_name, 'birth_date', p.birth_date, 'birth_place', st.birth_place,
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
