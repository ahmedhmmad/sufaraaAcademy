-- المرحلة 4C (spec/22، D90): تقييم الدورات: شرائح التقدير لكل دورة، ومكوّنات التقييم بأوزانها، ورصد الدرجات،
-- والحساب في الخادم (BR-3.6)، واعتماد النتائج عبر محرك الاعتماد (entity_type = course_result، الكيان = الدورة)،
-- ومن رصد لا يعتمد (D90-1)، ورأي الطلاب في الدورة. القراءة والكتابة عبر الدوال وحدها.

-- ---------------------------------------------------------------- الشرائح والحالة على الدورة
create function private.valid_grade_bands(p jsonb) returns boolean
language sql immutable set search_path = ''
as $$
  select jsonb_typeof(p) = 'array' and jsonb_array_length(p) between 1 and 10
    and not exists (select 1 from jsonb_array_elements(p) b
                     where jsonb_typeof(b -> 'min') <> 'number' or (b ->> 'min')::numeric not between 0 and 100
                        or char_length(btrim(coalesce(b ->> 'label', ''))) not between 1 and 40)
    and (select count(distinct (b ->> 'min')::numeric) from jsonb_array_elements(p) b) = jsonb_array_length(p)
$$;

alter table public.courses
  add column grade_bands jsonb not null default '[{"min": 60, "label": "مقبول"}, {"min": 70, "label": "جيد"}, {"min": 80, "label": "جيد جداً"}, {"min": 90, "label": "ممتاز"}]'::jsonb,
  add column results_status text not null default 'open' check (results_status in ('open', 'in_review', 'approved')),
  add column results_approved_at timestamptz,
  add column results_note text check (char_length(results_note) <= 2000);
alter table public.courses add constraint courses_grade_bands_check check (private.valid_grade_bands(grade_bands));

-- ما دون أدنى شريحة «راسب»
create function private.band_label(p_bands jsonb, p_score numeric) returns text
language sql immutable set search_path = ''
as $$
  select coalesce((select b ->> 'label' from jsonb_array_elements(p_bands) b
                    where p_score >= (b ->> 'min')::numeric order by (b ->> 'min')::numeric desc limit 1), 'راسب')
$$;

-- ---------------------------------------------------------------- الجداول
create table public.course_assessments (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses (id) on delete cascade,
  position smallint not null,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  weight numeric(5, 2) not null check (weight > 0 and weight <= 100),
  max_score numeric(6, 2) not null check (max_score > 0),
  unique (course_id, position)
);
create trigger trg_audit after insert or update or delete on public.course_assessments for each row execute function private.audit_row();

create table public.course_grades (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references public.course_assessments (id) on delete cascade,
  student_id uuid not null references public.students (id),
  score numeric(6, 2) not null check (score >= 0),
  graded_by uuid not null,
  graded_at timestamptz not null default now(),
  unique (assessment_id, student_id)
);
create trigger trg_audit after insert or update or delete on public.course_grades for each row execute function private.audit_row();

create table public.course_results (
  course_id uuid not null references public.courses (id) on delete cascade,
  student_id uuid not null references public.students (id),
  final_score numeric(5, 2),
  grade text,
  passed boolean,
  computed_at timestamptz not null default now(),
  primary key (course_id, student_id)
);

-- كل من رصد درجة في الدورة: لا يعتمد نتائجها (D90-1)
create table public.course_graders (
  course_id uuid not null references public.courses (id) on delete cascade,
  user_id uuid not null,
  primary key (course_id, user_id)
);

create table public.course_results_reopen_log (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses (id) on delete cascade,
  actor_id uuid not null,
  reason text not null check (char_length(btrim(reason)) between 3 and 2000),
  at timestamptz not null default now()
);

create table public.course_feedback (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses (id) on delete cascade,
  student_id uuid not null references public.students (id),
  rating smallint not null check (rating between 1 and 5),
  comment text check (char_length(comment) <= 2000),
  created_at timestamptz not null default now(),
  unique (course_id, student_id)
);

alter table public.course_assessments enable row level security;
alter table public.course_assessments force row level security;
alter table public.course_grades enable row level security;
alter table public.course_grades force row level security;
alter table public.course_results enable row level security;
alter table public.course_results force row level security;
alter table public.course_graders enable row level security;
alter table public.course_graders force row level security;
alter table public.course_results_reopen_log enable row level security;
alter table public.course_results_reopen_log force row level security;
alter table public.course_feedback enable row level security;
alter table public.course_feedback force row level security;
revoke all on public.course_assessments, public.course_grades, public.course_results, public.course_graders,
  public.course_results_reopen_log, public.course_feedback from anon, authenticated;

alter table public.workflow_definitions drop constraint workflow_definitions_entity_type_check;
alter table public.workflow_definitions add constraint workflow_definitions_entity_type_check
  check (entity_type in ('request', 'expense', 'payroll_run', 'student_reward', 'certificate', 'data_request', 'course_result'));

-- ---------------------------------------------------------------- الوصول
create function private.course_center(p_course uuid) returns uuid
language sql stable security definer set search_path = ''
as $$ select ci.center_id from public.courses co join public.circles ci on ci.id = co.circle_id where co.id = p_course $$;

-- طاقم الدورة: صلاحية قراءة الدرجات على مركزها، أو معلم حلقتها
create function private.course_staff_access(p_course uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.courses co join public.circles ci on ci.id = co.circle_id
     where co.id = p_course and (
       private.has_permission('course_grades.read', ci.center_id, 'course')
       or private.teaches_circle_for((select auth.uid()), co.circle_id)))
$$;

create function private.can_grade_course(p_course uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.courses co join public.circles ci on ci.id = co.circle_id
     where co.id = p_course and (
       private.has_permission('course_grades.write', ci.center_id, 'course')
       or private.teaches_circle_for((select auth.uid()), co.circle_id)))
$$;

create function private.can_manage_course(p_course uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and private.has_permission('courses.manage', private.course_center(p_course), 'course')
$$;

-- طلاب الدورة: المسجَّلون في حلقتها (النشطون والمنتهون، لا المنقولون)
create function private.course_students(p_course uuid) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select distinct e.student_id from public.enrollments e join public.courses co on co.circle_id = e.circle_id
   where co.id = p_course and e.status in ('active', 'ended')
$$;

create function private.workflow_entity_excluded(p_entity_type text, p_entity_id uuid, p_actor uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'course_result' then exists (select 1 from public.course_graders g where g.course_id = p_entity_id and g.user_id = p_actor)
    else false end
$$;

-- ---------------------------------------------------------------- الحساب (BR-3.6)
-- المجموع لطالب اكتملت درجاته فقط؛ ومن نقصت درجاته مجموعه null (يمنع الإرسال للاعتماد، D90-3)
create function private.recompute_course_results(p_course uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_bands jsonb; v_pass numeric; v_n int;
begin
  select grade_bands, pass_mark into v_bands, v_pass from public.courses where id = p_course;
  select count(*) into v_n from public.course_assessments where course_id = p_course;
  delete from public.course_results where course_id = p_course;
  insert into public.course_results (course_id, student_id, final_score, grade, passed)
  select p_course, s.sid, x.total, case when x.total is not null then private.band_label(v_bands, x.total) end,
         case when x.total is not null then x.total >= v_pass end
    from private.course_students(p_course) s(sid)
    cross join lateral (
      select case when v_n > 0 and count(g.id) = v_n then round(sum(g.score / a.max_score * a.weight), 2) end as total
        from public.course_assessments a
        left join public.course_grades g on g.assessment_id = a.id and g.student_id = s.sid
       where a.course_id = p_course) x;
end
$$;

-- ---------------------------------------------------------------- القراءة لطاقم الدورة
create function private.get_course_evaluation(p_course uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare co public.courses;
begin
  if not private.course_staff_access(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.read')); end if;
  select * into co from public.courses where id = p_course;
  return jsonb_build_object(
    'course', jsonb_build_object('id', co.id, 'circle_id', co.circle_id, 'title', co.title, 'pass_mark', co.pass_mark, 'grade_bands', co.grade_bands,
                                 'results_status', co.results_status, 'results_approved_at', co.results_approved_at, 'results_note', co.results_note,
                                 'start_date', co.start_date, 'end_date', co.end_date),
    'assessments', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'weight', a.weight, 'max_score', a.max_score) order by a.position)
                               from public.course_assessments a where a.course_id = p_course), '[]'::jsonb),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', st.id, 'name', p.full_name,
                            'grades', coalesce((select jsonb_object_agg(g.assessment_id, g.score) from public.course_grades g
                                                  join public.course_assessments a on a.id = g.assessment_id
                                                 where a.course_id = p_course and g.student_id = st.id), '{}'::jsonb),
                            'final_score', r.final_score, 'grade', r.grade, 'passed', r.passed) order by p.full_name)
                            from private.course_students(p_course) s(sid) join public.students st on st.id = s.sid
                            join public.profiles p on p.id = st.profile_id
                            left join public.course_results r on r.course_id = p_course and r.student_id = st.id), '[]'::jsonb),
    'can', jsonb_build_object('manage', private.can_manage_course(p_course) and co.results_status = 'open',
                              'grade', private.can_grade_course(p_course) and co.results_status = 'open',
                              'reopen', co.results_status = 'approved' and private.has_permission('course_results.approve', private.course_center(p_course), 'course')),
    'reopen_log', coalesce((select jsonb_agg(jsonb_build_object('reason', l.reason, 'at', l.at, 'actor', p.full_name) order by l.at desc)
                              from public.course_results_reopen_log l left join public.profiles p on p.id = l.actor_id where l.course_id = p_course), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- الإعداد (courses.manage)
-- p_items: [{id?, title, weight, max_score}] تستبدل القائمة كاملة؛ المجموع ≠ 100 يُحفظ ويمنع الإرسال للاعتماد فقط
create function private.set_course_assessments(p_course uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_item jsonb; v_pos smallint := 0; v_keep uuid[] := '{}'; v_id uuid;
begin
  if not private.can_manage_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'courses.manage')); end if;
  perform 1 from public.courses where id = p_course and results_status = 'open' for update;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_results_locked')); end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 20 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items')));
  end if;
  update public.course_assessments set position = position + 100 where course_id = p_course;
  begin
    for v_item in select * from jsonb_array_elements(p_items) loop
      v_pos := v_pos + 1;
      v_id := nullif(v_item ->> 'id', '')::uuid;
      if v_id is not null and exists (select 1 from public.course_assessments where id = v_id and course_id = p_course) then
        update public.course_assessments set position = v_pos, title = btrim(v_item ->> 'title'), weight = (v_item ->> 'weight')::numeric,
               max_score = (v_item ->> 'max_score')::numeric where id = v_id;
      else
        insert into public.course_assessments (course_id, position, title, weight, max_score)
        values (p_course, v_pos, btrim(v_item ->> 'title'), (v_item ->> 'weight')::numeric, (v_item ->> 'max_score')::numeric) returning id into v_id;
      end if;
      v_keep := v_keep || v_id;
    end loop;
  exception when check_violation or not_null_violation or invalid_text_representation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'row', v_pos));
  end;
  if exists (select 1 from public.course_grades g join public.course_assessments a on a.id = g.assessment_id
              where a.course_id = p_course and g.score > a.max_score) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('max_score'), 'reason', 'score_above_max'));
  end if;
  delete from public.course_assessments where course_id = p_course and not (id = any (v_keep));
  perform private.recompute_course_results(p_course);
  return private.get_course_evaluation(p_course);
end
$$;

create function private.set_course_grade_bands(p_course uuid, p_bands jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.can_manage_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'courses.manage')); end if;
  if p_bands is null or not private.valid_grade_bands(p_bands) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('grade_bands'), 'reason', 'template_bands_invalid'));
  end if;
  update public.courses set grade_bands = p_bands where id = p_course and results_status = 'open';
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_results_locked')); end if;
  perform private.recompute_course_results(p_course);
  return private.get_course_evaluation(p_course);
end
$$;

-- ---------------------------------------------------------------- الرصد
-- p_items: [{assessment_id, student_id, score}]؛ score = null يمسح الخانة. الحساب في الخادم بعد كل رصد
create function private.submit_course_grades(p_course uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare it jsonb; v_a public.course_assessments; v_student uuid; v_score numeric; v_actor uuid := (select auth.uid()); v_row int := 0;
begin
  if not private.can_grade_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.write')); end if;
  perform 1 from public.courses where id = p_course and results_status = 'open' for update;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_results_locked')); end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 5000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items')));
  end if;
  for it in select * from jsonb_array_elements(p_items) loop
    v_row := v_row + 1;
    select * into v_a from public.course_assessments where id = nullif(it ->> 'assessment_id', '')::uuid and course_id = p_course;
    if not found then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('assessment_id'), 'row', v_row)); end if;
    v_student := nullif(it ->> 'student_id', '')::uuid;
    if v_student is null or not exists (select 1 from private.course_students(p_course) s where s = v_student) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('student_id'), 'row', v_row, 'reason', 'student_not_in_course'));
    end if;
    if it -> 'score' is null or jsonb_typeof(it -> 'score') = 'null' then
      delete from public.course_grades where assessment_id = v_a.id and student_id = v_student;
      continue;
    end if;
    v_score := (it ->> 'score')::numeric;
    if v_score < 0 or v_score > v_a.max_score then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('score'), 'row', v_row, 'reason', 'score_above_max', 'max', v_a.max_score));
    end if;
    insert into public.course_grades (assessment_id, student_id, score, graded_by) values (v_a.id, v_student, v_score, v_actor)
    on conflict (assessment_id, student_id) do update set score = excluded.score, graded_by = excluded.graded_by, graded_at = now()
     where public.course_grades.score is distinct from excluded.score;
  end loop;
  insert into public.course_graders (course_id, user_id) values (p_course, v_actor) on conflict do nothing;
  perform private.recompute_course_results(p_course);
  return private.get_course_evaluation(p_course);
end
$$;

-- ---------------------------------------------------------------- الإرسال للاعتماد وأثره
create function private.submit_course_results(p_course uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_weights numeric; v_missing int; v_students int;
begin
  if not private.can_grade_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.write')); end if;
  perform 1 from public.courses where id = p_course and results_status = 'open' for update;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_results_locked')); end if;
  select coalesce(sum(weight), 0) into v_weights from public.course_assessments where course_id = p_course;
  if v_weights <> 100 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'weights_not_100', 'total', v_weights)); end if;
  select count(*) into v_students from private.course_students(p_course);
  if v_students = 0 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_has_no_students')); end if;
  select count(*) into v_missing from public.course_results where course_id = p_course and final_score is null;
  if v_missing > 0 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'grades_incomplete', 'students', v_missing)); end if;
  perform private.start_workflow('course_result', p_course, private.course_center(p_course), (select auth.uid()), null, null);
  update public.courses set results_status = 'in_review', results_note = null where id = p_course;
  return private.get_course_evaluation(p_course);
end
$$;

create function private.course_result_outcome(p_course uuid, p_outcome text, p_actor uuid, p_comment text) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_title text;
begin
  update public.courses set results_status = case when p_outcome = 'approved' then 'approved' else 'open' end,
         results_approved_at = case when p_outcome = 'approved' then now() end, results_note = nullif(btrim(p_comment), '')
   where id = p_course returning title into v_title;
  if p_outcome = 'approved' then
    -- إشعار الطلاب وأوليائهم (D85)
    perform private.notify(u.uid, 'course_results_approved', 'اعتُمدت نتيجة الدورة', v_title, '/my-results', 'course_result', p_course)
      from (select s.profile_id as uid from public.course_results r join public.students s on s.id = r.student_id where r.course_id = p_course
            union select g.guardian_id from public.course_results r join public.guardian_students g on g.student_id = r.student_id where r.course_id = p_course) u
     where u.uid is not null;
  end if;
end
$$;

-- إعادة الفتح بعد الاعتماد: بسبب مسجَّل، وتختفي النتيجة عن الطالب حتى إعادة الاعتماد
create function private.reopen_course_results(p_course uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not (private.current_user_active() and private.has_permission('course_results.approve', private.course_center(p_course), 'course')) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_results.approve'));
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'))); end if;
  update public.courses set results_status = 'open', results_approved_at = null where id = p_course and results_status = 'approved';
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_results_not_approved')); end if;
  insert into public.course_results_reopen_log (course_id, actor_id, reason) values (p_course, (select auth.uid()), btrim(p_reason));
  return private.get_course_evaluation(p_course);
end
$$;

-- الطالب وولي الأمر: النتائج المعتمدة فقط (BR-3.4)
create function private.my_course_results() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('course_id', co.id, 'course', co.title, 'student', p.full_name, 'final_score', r.final_score,
                   'grade', r.grade, 'passed', r.passed, 'approved_at', co.results_approved_at,
                   'feedback_given', exists (select 1 from public.course_feedback f where f.course_id = co.id and f.student_id = st.id),
                   'is_self', st.profile_id = (select auth.uid())) order by co.results_approved_at desc), '[]'::jsonb)
    from public.course_results r
    join public.courses co on co.id = r.course_id and co.results_status = 'approved'
    join public.students st on st.id = r.student_id
    join public.profiles p on p.id = st.profile_id
   where private.current_user_active()
     and (st.profile_id = (select auth.uid())
          or exists (select 1 from public.guardian_students g where g.student_id = st.id and g.guardian_id = (select auth.uid())))
$$;

-- ---------------------------------------------------------------- رأي الطالب في الدورة
create function private.submit_course_feedback(p_course uuid, p_rating int, p_comment text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_student uuid;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select st.id into v_student from public.students st
   where st.profile_id = (select auth.uid()) and st.id in (select * from private.course_students(p_course));
  if v_student is null then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_feedback.submit')); end if;
  begin
    insert into public.course_feedback (course_id, student_id, rating, comment) values (p_course, v_student, p_rating, nullif(btrim(p_comment), ''));
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('reason', 'feedback_already_submitted'));
    when check_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rating')));
  end;
  return jsonb_build_object('saved', true);
end
$$;

-- الإدارة ومشرف المركز ومشرف الدورات: الآراء فرداً فرداً؛ والمعلم: المتوسط والعدد فقط
create function private.get_course_feedback(p_course uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_full boolean := private.current_user_active() and private.has_permission('course_feedback.read', private.course_center(p_course), 'course');
begin
  if not (v_full or private.course_staff_access(p_course)) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_feedback.read')); end if;
  return jsonb_build_object(
    'count', (select count(*) from public.course_feedback where course_id = p_course),
    'average', (select round(avg(rating), 2) from public.course_feedback where course_id = p_course),
    'items', case when v_full then coalesce((select jsonb_agg(jsonb_build_object('rating', f.rating, 'comment', f.comment, 'at', f.created_at, 'student', p.full_name) order by f.created_at desc)
                                               from public.course_feedback f join public.students st on st.id = f.student_id join public.profiles p on p.id = st.profile_id
                                              where f.course_id = p_course), '[]'::jsonb) end);
end
$$;

-- ---------------------------------------------------------------- المسار الافتراضي (D90-4)
insert into public.workflow_definitions (id, entity_type, name, priority) values
  ('7f000000-0000-4000-8000-000000000002', 'course_result', 'نتائج الدورات: مشرف المركز ثم مشرف الدورات أو الإدارة', 0);
insert into public.workflow_steps (definition_id, step_no, name, approver_permissions, scope, can_edit, skip_if_requester_eligible) values
  ('7f000000-0000-4000-8000-000000000002', 1, 'مشرف المركز', '{course_results.approve:center}', 'entity_center', false, true),
  ('7f000000-0000-4000-8000-000000000002', 2, 'مشرف الدورات أو الإدارة', '{course_results.approve}', 'academy', false, false);

-- ---------------------------------------------------------------- الصلاحيات على الدوال
revoke all on function private.band_label(jsonb, numeric), private.course_center(uuid), private.course_staff_access(uuid),
  private.can_grade_course(uuid), private.can_manage_course(uuid), private.course_students(uuid), private.workflow_entity_excluded(text, uuid, uuid),
  private.recompute_course_results(uuid), private.course_result_outcome(uuid, text, uuid, text) from public, anon, authenticated;
revoke all on function private.valid_grade_bands(jsonb) from public, anon;
grant execute on function private.valid_grade_bands(jsonb) to authenticated;
revoke all on function private.set_course_assessments(uuid, jsonb), private.set_course_grade_bands(uuid, jsonb), private.submit_course_grades(uuid, jsonb),
  private.submit_course_results(uuid), private.reopen_course_results(uuid, text), private.get_course_evaluation(uuid), private.my_course_results(),
  private.submit_course_feedback(uuid, int, text), private.get_course_feedback(uuid) from public, anon;
grant execute on function private.set_course_assessments(uuid, jsonb), private.set_course_grade_bands(uuid, jsonb), private.submit_course_grades(uuid, jsonb),
  private.submit_course_results(uuid), private.reopen_course_results(uuid, text), private.get_course_evaluation(uuid), private.my_course_results(),
  private.submit_course_feedback(uuid, int, text), private.get_course_feedback(uuid) to authenticated;

create function public.set_course_assessments(p_course uuid, p_items jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_course_assessments(p_course, p_items) $$;
create function public.set_course_grade_bands(p_course uuid, p_bands jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_course_grade_bands(p_course, p_bands) $$;
create function public.submit_course_grades(p_course uuid, p_items jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.submit_course_grades(p_course, p_items) $$;
create function public.submit_course_results(p_course uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.submit_course_results(p_course) $$;
create function public.reopen_course_results(p_course uuid, p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.reopen_course_results(p_course, p_reason) $$;
create function public.get_course_evaluation(p_course uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_course_evaluation(p_course) $$;
create function public.my_course_results() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_course_results() $$;
create function public.submit_course_feedback(p_course uuid, p_rating int, p_comment text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.submit_course_feedback(p_course, p_rating, p_comment) $$;
create function public.get_course_feedback(p_course uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_course_feedback(p_course) $$;
revoke all on function public.set_course_assessments(uuid, jsonb), public.set_course_grade_bands(uuid, jsonb), public.submit_course_grades(uuid, jsonb),
  public.submit_course_results(uuid), public.reopen_course_results(uuid, text), public.get_course_evaluation(uuid), public.my_course_results(),
  public.submit_course_feedback(uuid, int, text), public.get_course_feedback(uuid) from public, anon;
grant execute on function public.set_course_assessments(uuid, jsonb), public.set_course_grade_bands(uuid, jsonb), public.submit_course_grades(uuid, jsonb),
  public.submit_course_results(uuid), public.reopen_course_results(uuid, text), public.get_course_evaluation(uuid), public.my_course_results(),
  public.submit_course_feedback(uuid, int, text), public.get_course_feedback(uuid) to authenticated;

-- ---------------------------------------------------------------- خطافات المحرك لنوع course_result
create or replace function private.workflow_outcome(p_entity_type text, p_entity_id uuid, p_outcome text, p_actor uuid, p_comment text) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_total numeric(14, 2);
begin
  if p_entity_type = 'course_result' then
    perform private.course_result_outcome(p_entity_id, p_outcome, p_actor, p_comment);
    return;
  end if;
  if p_entity_type <> 'request' then return; end if;
  perform private.request_flow_on();
  if p_outcome = 'approved' then
    update public.request_items set approved_quantity = quantity where request_id = p_entity_id and approved_quantity is null;
    select case when bool_or(coalesce(approved_unit_price, unit_price) is not null)
                then sum(approved_quantity * coalesce(approved_unit_price, unit_price)) end into v_total
      from public.request_items where request_id = p_entity_id;
  end if;
  update public.requests set status = p_outcome, decision_note = nullif(btrim(p_comment), ''), decided_by = p_actor, decided_at = now(),
         approved_total = case when p_outcome = 'approved' then v_total end
   where id = p_entity_id;
end
$$;

create or replace function private.workflow_entity_visible(p_entity_type text, p_entity_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'request' then exists (select 1 from public.requests r where r.id = p_entity_id and private.can_see_request(r.center_id, r.requester_id))
    when 'course_result' then private.course_staff_access(p_entity_id)
    else false end
$$;

create or replace function private.workflow_entity_label(p_entity_type text, p_entity_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case p_entity_type
    when 'request' then (select jsonb_build_object('number', r.number, 'title', r.title, 'center', c.name, 'priority', r.priority,
                                                  'estimated_total', r.estimated_total, 'requester', p.full_name,
                                                  'kind', 'طلبية', 'link', '/requests/' || r.id)
                           from public.requests r join public.centers c on c.id = r.center_id left join public.profiles p on p.id = r.requester_id
                          where r.id = p_entity_id)
    when 'course_result' then (select jsonb_build_object('number', '', 'title', co.title, 'center', ce.name, 'kind', 'نتائج دورة',
                                                        'link', '/circles/' || co.circle_id || '/evaluation')
                                 from public.courses co join public.circles ci on ci.id = co.circle_id join public.centers ce on ce.id = ci.center_id
                                where co.id = p_entity_id)
    else '{}'::jsonb end
$$;

create or replace function private.workflow_actor_mode(i public.workflow_instances, p_actor uuid, p_aal text) returns text
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_step jsonb := private.workflow_current_step(i);
begin
  if v_step is null or i.status <> 'in_progress' or p_actor = i.requester_id then return null; end if;
  if private.workflow_entity_excluded(i.entity_type, i.entity_id, p_actor) then return null; end if;
  if not coalesce((v_step ->> 'allow_same_actor_as_previous')::boolean, false) and exists (
       select 1 from public.workflow_actions a where a.instance_id = i.id and a.cycle = i.cycle and a.actor_id = p_actor and a.action = 'approve') then
    return null;
  end if;
  if private.workflow_step_eligible(p_actor, p_aal, v_step, i.center_id) then return 'normal'; end if;
  if private.workflow_step_escalated(v_step, i.center_id, i.requester_id)
     and private.has_permission_for(p_actor, 'approvals.escalated', null, p_aal) then
    return 'escalated';
  end if;
  return null;
end
$$;

create or replace function private.act_on_approval(p_instance uuid, p_step_no int, p_expected_version int, p_action text, p_comment text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  i public.workflow_instances;
  v_actor uuid := (select auth.uid());
  v_aal text := (select auth.jwt() ->> 'aal');
  v_mode text;
  v_steps int;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_action not in ('approve', 'reject', 'return', 'return_prev') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('action')));
  end if;
  if p_action in ('reject', 'return', 'return_prev') and char_length(btrim(coalesce(p_comment, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('comment')));
  end if;
  -- (1) القفل
  select * into i from public.workflow_instances where id = p_instance for update;
  if not found then perform private.raise_error('not_found'); end if;
  -- (2) الحالة، (3) الخطوة (لا تخطي، AC-5.3)، (4) النسخة (AC-5.2)
  if i.status <> 'in_progress' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'workflow_not_in_progress')); end if;
  if p_step_no is distinct from i.current_step then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'wrong_step')); end if;
  if p_expected_version is distinct from i.version then perform private.raise_error('stale_version'); end if;
  if p_action = 'return_prev' and i.current_step <= 1 then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_previous_step'));
  end if;
  -- (6) SoD-1: صاحب الطلب لا يعتمد طلبه
  if v_actor = i.requester_id then perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_requester')); end if;
  -- (7) SoD-2: لا يعتمد الشخص نفسه خطوتين في الدورة نفسها إلا بإعداد الخطوة (D27/D83)
  if not coalesce((private.workflow_current_step(i) ->> 'allow_same_actor_as_previous')::boolean, false) and exists (
       select 1 from public.workflow_actions a where a.instance_id = i.id and a.cycle = i.cycle and a.actor_id = v_actor and a.action = 'approve') then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_same_actor'));
  end if;
  -- D90-1: من شارك في إعداد الكيان (مثل رصد درجات الدورة) لا يعتمده
  if private.workflow_entity_excluded(i.entity_type, i.entity_id, v_actor) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_preparer'));
  end if;
  -- (5) الصلاحية في النطاق، أو التصعيد
  v_mode := private.workflow_actor_mode(i, v_actor, v_aal);
  if v_mode is null then perform private.raise_error('forbidden', jsonb_build_object('permission', 'approvals')); end if;
  -- (8) الإدراج (فريد لكل خطوة ودورة)
  insert into public.workflow_actions (instance_id, step_no, cycle, actor_id, action, escalated, comment)
  values (i.id, i.current_step, i.cycle, v_actor, p_action, v_mode = 'escalated', nullif(btrim(p_comment), ''));
  -- (9) الانتقال
  v_steps := jsonb_array_length(i.definition_snapshot -> 'steps');
  if p_action = 'approve' and i.current_step < v_steps then
    update public.workflow_instances set current_step = current_step + 1, version = version + 1, updated_at = now() where id = i.id returning * into i;
  elsif p_action = 'approve' then
    update public.workflow_instances set status = 'approved', version = version + 1, updated_at = now() where id = i.id returning * into i;
    perform private.workflow_outcome(i.entity_type, i.entity_id, 'approved', v_actor, p_comment);
  elsif p_action = 'reject' then
    update public.workflow_instances set status = 'rejected', version = version + 1, updated_at = now() where id = i.id returning * into i;
    perform private.workflow_outcome(i.entity_type, i.entity_id, 'rejected', v_actor, p_comment);
  elsif p_action = 'return_prev' then
    -- D89: إعادة للخطوة السابقة (لا لصاحب الطلب): دورة جديدة تبدأ من الخطوة السابقة، والتعديلات على الكيان باقية
    update public.workflow_instances set cycle = cycle + 1, current_step = current_step - 1, version = version + 1, updated_at = now()
     where id = i.id returning * into i;
  else
    update public.workflow_instances set status = 'returned', cycle = cycle + 1, current_step = 1, version = version + 1, updated_at = now()
     where id = i.id returning * into i;
    perform private.workflow_outcome(i.entity_type, i.entity_id, 'returned', v_actor, p_comment);
  end if;
  -- (10) الإشعارات: مع 6-ب (D83)
  return jsonb_build_object('id', i.id, 'status', i.status, 'current_step', i.current_step, 'cycle', i.cycle, 'version', i.version,
                            'escalated', v_mode = 'escalated');
end
$$;
