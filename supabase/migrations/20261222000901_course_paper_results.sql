-- spec/117: نتيجة دورة من كشف ورقي بتقدير اللجنة كما كُتب، والدرجة تُترك فارغة إن لم تُكتب (لا درجات مخترعة).
-- الاعتماد وطلب الشهادة بالمسار القائم (D258، D275)، وعلامة النظري المدخلة في كشف الدورة تبقى إن لم تكن للاختبار درجة.
alter table public.exam_results alter column total drop not null;

-- حكم اللجنة أولاً، ولو بلا درجة
create or replace function private.course_result_passed(r public.course_results, p_pass_mark numeric) returns boolean
language sql immutable set search_path = ''
as $$
  select case when r.source_exam_id is not null and r.exam_passed is not null then r.exam_passed
              when r.theory_mark is null then null
              else r.theory_mark >= p_pass_mark end
$$;

create or replace function private.apply_course_final(p_exam uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare e public.exams; v_date date; x record; v_paper boolean;
begin
  select * into e from public.exams where id = p_exam;
  if e.kind <> 'course_final' or e.course_id is null then return; end if;
  v_paper := coalesce((e.template_snapshot ->> 'paper')::boolean, false);
  v_date := coalesce((e.scheduled_at at time zone (select c.timezone from public.centers c where c.id = e.center_id))::date,
                     private.center_today(e.center_id));
  for x in select r.student_id, r.total, r.passed, r.grade from public.exam_results r
            where r.exam_id = e.id and r.student_id in (select s from private.course_students(e.course_id) s) loop
    insert into public.course_results (course_id, student_id, theory_mark, exam_date, source_exam_id, exam_passed, committee_grade)
    values (e.course_id, x.student_id, x.total, v_date, e.id, x.passed, case when v_paper then x.grade end)
    on conflict (course_id, student_id) do update
      set theory_mark = coalesce(excluded.theory_mark, course_results.theory_mark), exam_date = excluded.exam_date,
          source_exam_id = excluded.source_exam_id, exam_passed = excluded.exam_passed,
          committee_grade = coalesce(excluded.committee_grade, course_results.committee_grade);
    perform private.apply_course_exam(e.course_id, x.student_id, true);
  end loop;
end
$$;

create or replace function private.revert_course_final(p_exam uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare e public.exams; x record;
begin
  select * into e from public.exams where id = p_exam;
  if e.kind <> 'course_final' or e.course_id is null then return; end if;
  for x in select r.student_id, er.total from public.course_results r
             left join public.exam_results er on er.exam_id = e.id and er.student_id = r.student_id
            where r.course_id = e.course_id and r.source_exam_id = e.id loop
    -- بلا درجة في الاختبار: علامة الكشف ليست منه فتبقى
    update public.course_results set theory_mark = case when x.total is null then theory_mark end,
           exam_date = null, source_exam_id = null, exam_passed = null
     where course_id = e.course_id and student_id = x.student_id;
    perform private.apply_course_exam(e.course_id, x.student_id, true);
  end loop;
end
$$;

CREATE OR REPLACE FUNCTION private.save_course_sheet(p_course uuid, p_rows jsonb, p_members jsonb, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      -- نتيجة كشف ورقي بلا درجة: حفظ الكشف لا يفصلها عن اختبارها ولا يمسّ تاريخها
      if v_mark is null then
        select r.exam_date into v_date from public.course_results r
         where r.course_id = p_course and r.student_id = v_student and r.source_exam_id is not null and r.theory_mark is null;
      end if;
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
$function$;

-- إدخال كشف ورقي: اختبار «نهائي دورة» مرصود بانتظار اعتماد مشرف المركز.
-- p_rows: [{student_id, grade, passed, total|null, notes|null}]. داخلية فقط: لا غلاف في public ولا منح لأحد.
create function private.record_paper_course_exam(p_course uuid, p_title text, p_exam_date date, p_examiner uuid, p_rows jsonb) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare co public.courses; ci public.circles; t public.evaluation_templates; v_exam uuid; it jsonb; v_student uuid; v_tz text;
begin
  select * into co from public.courses where id = p_course;
  if not found then perform private.raise_error('not_found'); end if;
  select * into ci from public.circles where id = co.circle_id;
  if (select auth.uid()) is null then perform private.raise_error('forbidden'); end if;
  perform private.require_perm('exams.score', ci.center_id, 'course');
  if exists (select 1 from public.exams where course_id = p_course and kind = 'course_final' and status <> 'cancelled') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'course_final_exists'));
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 or p_exam_date is null
     or p_exam_date > private.center_today(ci.center_id) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows', 'exam_date')));
  end if;
  select * into t from public.evaluation_templates where kind = 'course_final' and active order by updated_at desc limit 1;
  if not found then perform private.raise_error('not_found'); end if;
  select timezone into v_tz from public.centers where id = ci.center_id;
  insert into public.exams (title, kind, template_id, template_snapshot, circle_id, center_id, course_id, scheduled_at, examiner_id, status)
  values (btrim(p_title), 'course_final', t.id,
          jsonb_build_object('name', t.name, 'version', t.version, 'kind', t.kind, 'criteria', t.criteria, 'grade_bands', t.grade_bands, 'paper', true),
          ci.id, ci.center_id, p_course, (p_exam_date + time '12:00') at time zone v_tz, p_examiner, 'scored')
  returning id into v_exam;
  for it in select * from jsonb_array_elements(p_rows) loop
    v_student := (it ->> 'student_id')::uuid;
    if not exists (select 1 from private.course_students(p_course) s where s = v_student) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('student_id'), 'reason', 'student_not_in_course'));
    end if;
    if nullif(btrim(coalesce(it ->> 'grade', '')), '') is null or jsonb_typeof(it -> 'passed') is distinct from 'boolean' then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('grade', 'passed')));
    end if;
    insert into public.exam_candidates (exam_id, student_id) values (v_exam, v_student);
    insert into public.exam_results (exam_id, student_id, center_id, scores, mistakes, hesitations, total, grade, passed, notes, entered_by)
    values (v_exam, v_student, ci.center_id, '{}', 0, 0, (it ->> 'total')::numeric, btrim(it ->> 'grade'), (it ->> 'passed')::boolean,
            nullif(btrim(coalesce(it ->> 'notes', '')), ''), (select auth.uid()));
  end loop;
  return v_exam;
end
$$;
revoke all on function private.record_paper_course_exam(uuid, text, date, uuid, jsonb) from public, anon, authenticated;
