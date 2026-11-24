-- D168 (spec/68): تقييم الدورة بعلامة نظرية وتقدير لجنة الاختبار (يعدّل D48 وD90). إضافي بلا حذف: تبقى جداول المكوّنات والدرجات
-- والنتائج المعتمدة سابقاً للاطلاع. الكشف الجديد: العلامة النظرية والتقدير والملاحظات لكل طالب، وأعضاء اللجنة، وملاحظات الدورة،
-- ومكان الميلاد على الطالب، وإيقاف الدورة عند تصدير الدرجات (stopped_at). القراءة والكتابة عبر الدوال وحدها.

alter table public.students add column birth_place text check (char_length(birth_place) <= 120);

alter table public.courses
  add column committee_notes text check (char_length(committee_notes) <= 2000),
  add column stopped_at timestamptz;

alter table public.course_results
  add column theory_mark numeric(6, 2) check (theory_mark >= 0),
  add column committee_grade text check (char_length(committee_grade) <= 40),
  add column notes text check (char_length(notes) <= 500);

create table public.course_committee_members (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses (id) on delete cascade,
  position smallint not null,
  title text not null check (char_length(btrim(title)) between 1 and 80),
  name text not null check (char_length(btrim(name)) between 1 and 120),
  unique (course_id, position)
);
create trigger trg_audit after insert or update or delete on public.course_committee_members for each row execute function private.audit_row();
alter table public.course_committee_members enable row level security;
alter table public.course_committee_members force row level security;
revoke all on public.course_committee_members from anon, authenticated;

-- ---------------------------------------------------------------- القراءة
create function private.get_course_sheet(p_course uuid) returns jsonb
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
                                 'gender', ci.gender, 'committee_notes', co.committee_notes, 'stopped_at', co.stopped_at),
    'center', v_center,
    'director', (select jsonb_build_object('name', p.full_name, 'gender', p.gender)
                   from public.center_memberships m join public.profiles p on p.id = m.user_id
                  where m.center_id = ci.center_id and m.role = 'center_supervisor' and m.active
                  order by m.created_at limit 1),
    'teacher', (select jsonb_build_object('name', p.full_name, 'gender', p.gender)
                  from public.circle_teachers t join public.profiles p on p.id = t.user_id
                 where t.circle_id = co.circle_id and t.kind = 'main' and t.valid_to is null limit 1),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', st.id, 'name', p.full_name, 'birth_date', p.birth_date, 'birth_place', st.birth_place,
                            'phone', p.phone, 'theory_mark', r.theory_mark, 'committee_grade', r.committee_grade, 'notes', r.notes) order by p.full_name)
                            from private.course_students(p_course) s(sid) join public.students st on st.id = s.sid
                            join public.profiles p on p.id = st.profile_id
                            left join public.course_results r on r.course_id = p_course and r.student_id = st.id), '[]'::jsonb),
    'committee', coalesce((select jsonb_agg(jsonb_build_object('title', m.title, 'name', m.name) order by m.position)
                             from public.course_committee_members m where m.course_id = p_course), '[]'::jsonb),
    'can', jsonb_build_object('grade', private.can_grade_course(p_course)));
end
$$;

-- ---------------------------------------------------------------- الحفظ
-- p_rows: [{student_id, theory_mark|null, committee_grade, notes, birth_place}]؛ p_members: [{title, name}] تستبدل القائمة؛ p_notes نص الدورة
create function private.save_course_sheet(p_course uuid, p_rows jsonb, p_members jsonb, p_notes text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare it jsonb; v_student uuid; v_mark numeric; v_row int := 0; v_pos smallint := 0;
begin
  if not private.can_grade_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.write')); end if;
  if jsonb_typeof(coalesce(p_rows, '[]'::jsonb)) <> 'array' or jsonb_typeof(coalesce(p_members, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_rows, '[]'::jsonb)) > 5000 or jsonb_array_length(coalesce(p_members, '[]'::jsonb)) > 20 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows')));
  end if;
  begin
    for it in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
      v_row := v_row + 1;
      v_student := nullif(it ->> 'student_id', '')::uuid;
      if v_student is null or not exists (select 1 from private.course_students(p_course) s where s = v_student) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('student_id'), 'row', v_row, 'reason', 'student_not_in_course'));
      end if;
      v_mark := nullif(btrim(coalesce(it ->> 'theory_mark', '')), '')::numeric;
      insert into public.course_results (course_id, student_id, theory_mark, committee_grade, notes)
      values (p_course, v_student, v_mark, nullif(btrim(coalesce(it ->> 'committee_grade', '')), ''), nullif(btrim(coalesce(it ->> 'notes', '')), ''))
      on conflict (course_id, student_id) do update
        set theory_mark = excluded.theory_mark, committee_grade = excluded.committee_grade, notes = excluded.notes;
      if it ? 'birth_place' then
        update public.students set birth_place = nullif(btrim(coalesce(it ->> 'birth_place', '')), '') where id = v_student;
      end if;
    end loop;
    delete from public.course_committee_members where course_id = p_course;
    for it in select * from jsonb_array_elements(coalesce(p_members, '[]'::jsonb)) loop
      v_pos := v_pos + 1;
      insert into public.course_committee_members (course_id, position, title, name) values (p_course, v_pos, btrim(it ->> 'title'), btrim(it ->> 'name'));
    end loop;
    update public.courses set committee_notes = nullif(btrim(coalesce(p_notes, '')), '') where id = p_course;
  exception when check_violation or not_null_violation or invalid_text_representation or numeric_value_out_of_range then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'row', v_row));
  end;
  return private.get_course_sheet(p_course);
end
$$;

-- تصدير الدرجات يوقف الدورة (D168-2): تاريخ الإيقاف يُسجَّل مرة واحدة؛ وتواريخ الدورة تبقى قابلة للتعديل
create function private.stop_course(p_course uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.can_grade_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.write')); end if;
  update public.courses set stopped_at = coalesce(stopped_at, now()) where id = p_course;
  return private.get_course_sheet(p_course);
end
$$;

revoke all on function private.get_course_sheet(uuid), private.save_course_sheet(uuid, jsonb, jsonb, text), private.stop_course(uuid) from public, anon;
grant execute on function private.get_course_sheet(uuid), private.save_course_sheet(uuid, jsonb, jsonb, text), private.stop_course(uuid) to authenticated;

create function public.get_course_sheet(p_course uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_course_sheet(p_course) $$;
create function public.save_course_sheet(p_course uuid, p_rows jsonb, p_members jsonb, p_notes text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.save_course_sheet(p_course, p_rows, p_members, p_notes) $$;
create function public.stop_course(p_course uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.stop_course(p_course) $$;
revoke all on function public.get_course_sheet(uuid), public.save_course_sheet(uuid, jsonb, jsonb, text), public.stop_course(uuid) from public, anon;
grant execute on function public.get_course_sheet(uuid), public.save_course_sheet(uuid, jsonb, jsonb, text), public.stop_course(uuid) to authenticated;
