-- spec/105: رصد درجة الاختبار من 100، والنجاح ينهي الدورة للطالب أو ينقله إلى برنامج آخر في حلقة التحفيظ.
-- (أ) الدورة: theory_mark صار «درجة الاختبار» (0–100) بتاريخ؛ النجاح (≥ pass_mark) ينهي تسجيل الطالب في الدورة بتاريخ الاختبار،
--     ويبقى في الكشف. والراسب يبقى مسجّلاً؛ وتحويل ناجح إلى راسب يعيد تسجيله نشطاً، للإدارة وحدها.
-- (ب) التحفيظ: برامج «لها اختبار نهائي» بدرجة نجاح؛ المعلم يرصد، والنجاح يتطلب البرنامج التالي وينفذ فترةً من تاريخ الاختبار (D237).

-- ---------------------------------------------------------------- الأعمدة
-- not valid: الحد يُفرض على كل رصد جديد دون إسقاط الهجرة إن كانت في القاعدة علامات قديمة فوق 100
alter table public.course_results
  add constraint course_results_mark_100 check (theory_mark is null or theory_mark <= 100) not valid,
  add column exam_date date,
  add column passed_enrollment_id uuid references public.enrollments (id) on delete set null;

alter table public.hifz_programs
  add column has_exam boolean not null default false,
  add column exam_pass_mark numeric(5, 2) not null default 60 check (exam_pass_mark between 0 and 100);

alter table public.enrollment_state_log drop constraint enrollment_state_log_source_check;
alter table public.enrollment_state_log add constraint enrollment_state_log_source_check
  check (source in ('manual', 'auto', 'attendance', 'monthly_end', 'exam'));

create table public.program_exam_results (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  program text not null references public.hifz_programs (code),
  mark numeric(5, 2) not null check (mark between 0 and 100),
  pass_mark numeric(5, 2) not null,
  passed boolean not null,
  exam_date date not null,
  next_program text references public.hifz_programs (code),
  notes text check (char_length(notes) <= 500),
  recorded_by uuid,
  recorded_at timestamptz not null default now(),
  check (not passed or next_program is not null)
);
create index program_exam_results_student_idx on public.program_exam_results (student_id, exam_date);
create trigger trg_audit after insert or update or delete on public.program_exam_results for each row execute function private.audit_row();
alter table public.program_exam_results enable row level security;
alter table public.program_exam_results force row level security;
create policy program_exam_results_select on public.program_exam_results for select to authenticated
  using (private.has_student_perm('students.read', student_id));
revoke all on public.program_exam_results from public, anon, authenticated;
grant select on public.program_exam_results to authenticated;

-- ---------------------------------------------------------------- كشف الدورة (يمدّ D168)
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
                            'passed', case when r.theory_mark is null then null else r.theory_mark >= co.pass_mark end,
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

-- النجاح ينهي التسجيل والرسوب بعد نجاح يعيده (للإدارة)؛ يُستدعى من save_course_sheet لكل صف فيه درجة
create function private.apply_course_exam(p_course uuid, p_student uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare co public.courses; r public.course_results; e public.enrollments; v_passed boolean;
begin
  select * into co from public.courses where id = p_course;
  select * into r from public.course_results where course_id = p_course and student_id = p_student for update;
  if r.theory_mark is null then
    v_passed := false;
  else
    v_passed := r.theory_mark >= co.pass_mark;
  end if;

  if v_passed then
    select * into e from public.enrollments where student_id = p_student and circle_id = co.circle_id and status = 'active' for update;
    if found then
      update public.enrollments set status = 'ended', end_date = greatest(start_date, r.exam_date) where id = e.id;
      update public.course_results set passed_enrollment_id = e.id where course_id = p_course and student_id = p_student;
      insert into public.enrollment_state_log (enrollment_id, student_id, circle_id, center_id, from_state, to_state, source, reason, indicator, changed_by)
      values (e.id, e.student_id, e.circle_id, e.center_id, private.state_label(e.attendance_state, e.pause_reason), 'انتهى التسجيل', 'exam',
              'أنهى الدورة بنجاح', jsonb_build_object('mark', r.theory_mark, 'pass_mark', co.pass_mark, 'exam_date', r.exam_date), (select auth.uid()));
    end if;
  elsif r.passed_enrollment_id is not null then
    -- تصحيح ناجح إلى راسب: يعيد التسجيل الذي أنهاه الاختبار، للإدارة وحدها (spec/105 س2)
    if not private.has_permission('settings.manage', null) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage', 'reason', 'reopen_passed_student'));
    end if;
    select * into e from public.enrollments where id = r.passed_enrollment_id for update;
    if e.status = 'ended' and not exists (select 1 from public.enrollments x where x.student_id = e.student_id and x.circle_id = e.circle_id and x.status = 'active') then
      update public.enrollments set status = 'active', end_date = null where id = e.id;
      insert into public.enrollment_state_log (enrollment_id, student_id, circle_id, center_id, from_state, to_state, source, reason, changed_by)
      values (e.id, e.student_id, e.circle_id, e.center_id, 'انتهى التسجيل', private.state_label(e.attendance_state, e.pause_reason), 'exam',
              'تصحيح الدرجة إلى رسوب', (select auth.uid()));
    end if;
    update public.course_results set passed_enrollment_id = null where course_id = p_course and student_id = p_student;
  end if;
end
$$;
revoke all on function private.apply_course_exam(uuid, uuid) from public, anon, authenticated;

-- p_rows: [{student_id, theory_mark|null, exam_date|null, committee_grade, notes, birth_place}]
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
            committee_grade = excluded.committee_grade, notes = excluded.notes;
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

-- ---------------------------------------------------------------- اختبار برنامج التحفيظ
create function private.set_program_exam(p_code text, p_has_exam boolean, p_pass_mark numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare h public.hifz_programs;
begin
  if not private.has_permission('settings.manage', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage')); end if;
  if p_pass_mark is not null and (p_pass_mark < 0 or p_pass_mark > 100) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('exam_pass_mark')));
  end if;
  update public.hifz_programs set has_exam = coalesce(p_has_exam, has_exam), exam_pass_mark = coalesce(p_pass_mark, exam_pass_mark)
   where code = p_code returning * into h;
  if not found then perform private.raise_error('not_found'); end if;
  return to_jsonb(h);
end
$$;

create function private.can_record_program_exam(p_enrollment uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.enrollments e join public.circles c on c.id = e.circle_id
     where e.id = p_enrollment and (
       private.has_permission('enrollments.manage', c.center_id, c.type)
       or private.teaches_circle_for((select auth.uid()), e.circle_id)))
$$;

create function private.record_program_exam(p_enrollment uuid, p_mark numeric, p_exam_date date, p_next_program text, p_notes text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.enrollments; c public.circles; h public.hifz_programs; v_today date; v_date date; v_passed boolean; res public.program_exam_results;
begin
  select * into e from public.enrollments where id = p_enrollment for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_record_program_exam(p_enrollment) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'enrollments.manage'));
  end if;
  select * into c from public.circles where id = e.circle_id;
  if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
  if c.type = 'course' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_exam_in_sheet')); end if;
  select * into h from public.hifz_programs where code = e.program;
  if not found or not h.has_exam then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_has_no_exam')); end if;
  if p_mark is null or p_mark < 0 or p_mark > 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('mark'), 'reason', 'mark_out_of_range'));
  end if;
  v_today := private.center_today(c.center_id);
  v_date := coalesce(p_exam_date, v_today);
  if v_date > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('exam_date'), 'reason', 'exam_date_future'));
  end if;
  if v_date < e.start_date then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('exam_date'), 'reason', 'before_enrollment'));
  end if;
  -- المعلم ضمن الشهر الجاري؛ وما قبله للإدارة (يتسق مع D237)
  if v_date < date_trunc('month', v_today)::date and not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage', 'reason', 'backdated_exam'));
  end if;
  v_passed := p_mark >= h.exam_pass_mark;
  if v_passed then
    if p_next_program is null or p_next_program = e.program then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('next_program'), 'reason', 'next_program_required'));
    end if;
    if not (p_next_program = any (c.programs)) or not exists (select 1 from public.hifz_programs x where x.code = p_next_program and x.active) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
    end if;
  end if;

  insert into public.program_exam_results (enrollment_id, student_id, program, mark, pass_mark, passed, exam_date, next_program, notes, recorded_by)
  values (e.id, e.student_id, e.program, p_mark, h.exam_pass_mark, v_passed, v_date, case when v_passed then p_next_program end,
          nullif(btrim(coalesce(p_notes, '')), ''), (select auth.uid()))
  returning * into res;

  if v_passed then
    insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by)
    values (e.id, v_date, p_next_program, e.course_program_id, e.student_id, (select auth.uid()))
    on conflict (enrollment_id, valid_from) do update set program = excluded.program, set_by = excluded.set_by, set_at = now();
    perform private.sync_enrollment_program(e.id);
  end if;
  return to_jsonb(res);
end
$$;

create function private.list_program_exams(p_student uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when not private.has_student_perm('students.read', p_student) then '[]'::jsonb else
    coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'enrollment_id', r.enrollment_id, 'program', r.program, 'program_name', hp.name,
                'mark', r.mark, 'pass_mark', r.pass_mark, 'passed', r.passed, 'exam_date', r.exam_date,
                'next_program', r.next_program, 'next_program_name', np.name, 'notes', r.notes, 'recorded_by_name', pr.full_name)
                order by r.exam_date desc, r.recorded_at desc)
               from public.program_exam_results r
               join public.hifz_programs hp on hp.code = r.program
               left join public.hifz_programs np on np.code = r.next_program
               left join public.profiles pr on pr.id = r.recorded_by
              where r.student_id = p_student), '[]'::jsonb) end
$$;

revoke all on function private.set_program_exam(text, boolean, numeric), private.can_record_program_exam(uuid),
  private.record_program_exam(uuid, numeric, date, text, text), private.list_program_exams(uuid) from public, anon;
grant execute on function private.set_program_exam(text, boolean, numeric), private.can_record_program_exam(uuid),
  private.record_program_exam(uuid, numeric, date, text, text), private.list_program_exams(uuid) to authenticated;

create function public.set_program_exam(p_code text, p_has_exam boolean, p_pass_mark numeric default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_program_exam(p_code, p_has_exam, p_pass_mark) $$;
create function public.record_program_exam(p_enrollment uuid, p_mark numeric, p_exam_date date default null, p_next_program text default null, p_notes text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.record_program_exam(p_enrollment, p_mark, p_exam_date, p_next_program, p_notes) $$;
create function public.list_program_exams(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_program_exams(p_student) $$;
revoke all on function public.set_program_exam(text, boolean, numeric), public.record_program_exam(uuid, numeric, date, text, text),
  public.list_program_exams(uuid) from public, anon;
grant execute on function public.set_program_exam(text, boolean, numeric), public.record_program_exam(uuid, numeric, date, text, text),
  public.list_program_exams(uuid) to authenticated;
