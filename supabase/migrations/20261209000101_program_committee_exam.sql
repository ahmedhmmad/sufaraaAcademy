-- spec/107 (D-TBD): اختبار البرنامج الفرعي بلجنة. قالب لكل برنامج (درجة من 100، شرائح تقدير، درجة نجاح)،
-- والمعلم ينشئ الاختبار لطلاب برنامج واحد من حلقته ويختار لجنة من معلمي المركز نفسه، فيبدأ الرصد مباشرة،
-- ويرصد أي عضو في اللجنة. يحل محل رصد D250 (record_program_exam) في كل البرامج؛ ونتائج D250 تبقى للقراءة.

-- ---------------------------------------------------------------- الأنواع
do $do$
declare r record;
begin
  for r in select conrelid::regclass::text as t, conname from pg_constraint
            where conrelid in ('public.exams'::regclass, 'public.evaluation_templates'::regclass) and contype = 'c'
              and pg_get_constraintdef(oid) like '%kind%course_test%' loop
    execute format('alter table %s drop constraint %I', r.t, r.conname);
  end loop;
end
$do$;
alter table public.exams add constraint exams_kind_check
  check (kind in ('juz_test', 'monthly', 'recital', 'khatm', 'course_final', 'course_test', 'program_final'));
alter table public.evaluation_templates add constraint evaluation_templates_kind_check
  check (kind in ('juz_test', 'monthly', 'recital', 'khatm', 'course_final', 'course_test', 'program_final'));

-- القوائم المكتوبة في دالتي الإنشاء
do $do$
declare
  v_fn text;
  v_def text;
  v_new text;
begin
  -- create_exam يقبل النوع، وقالب البرنامج لا يصلح إلا لاختبار برنامج (والعكس)
  v_fn := 'private.create_exam(text,text,uuid,uuid,uuid,uuid[],int,int,timestamptz,uuid,uuid)';
  v_def := pg_get_functiondef(v_fn::regprocedure);
  v_new := replace(v_def, $q$'course_final', 'course_test')$q$, $q$'course_final', 'course_test', 'program_final')$q$);
  v_new := replace(v_new, $q$if (t.kind like 'course%') <> (p_kind like 'course%') then$q$,
                          $q$if (t.kind like 'course%') <> (p_kind like 'course%') or (t.kind = 'program_final') <> (p_kind = 'program_final') then$q$);
  if v_new = v_def or v_new not like '%program_final'') <> (p_kind%' then raise exception 'create_exam patch failed'; end if;
  execute v_new;

  -- قالب البرنامج (program_final، الاسم 'program:<code>') لا يُنشأ ولا يُعدَّل من شاشة القوالب:
  -- قائمة الأنواع فيها تبقى بلا program_final، ويُرفض الاسم المحجوز؛ set_program_exam_template يكتب الصف بنفسه
  v_fn := 'private.upsert_evaluation_template(text,text,jsonb,jsonb,uuid)';
  v_def := pg_get_functiondef(v_fn::regprocedure);
  v_new := replace(v_def, $q$  -- إصدار جديد: النوع ثابت لاسم القالب$q$,
                          $q$  if v_name like 'program:%' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name')));
  end if;
  -- إصدار جديد: النوع ثابت لاسم القالب$q$);
  if v_new = v_def then raise exception 'upsert_evaluation_template patch failed'; end if;
  execute v_new;

  v_fn := 'private.set_evaluation_template_active(uuid,boolean)';
  v_def := pg_get_functiondef(v_fn::regprocedure);
  v_new := replace(v_def, $q$  if p_active is null then$q$,
                          $q$  if t.kind = 'program_final' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_template_managed_in_settings'));
  end if;
  if p_active is null then$q$);
  if v_new = v_def then raise exception 'set_evaluation_template_active patch failed'; end if;
  execute v_new;
end
$do$;

-- ---------------------------------------------------------------- الأعمدة والجداول
alter table public.hifz_programs add column exam_template_id uuid references public.evaluation_templates (id);

alter table public.exams
  add column program text references public.hifz_programs (code),
  add column exam_date date,
  add constraint exams_program_final_program check (kind <> 'program_final' or (program is not null and exam_date is not null));
alter table public.exam_candidates
  add column next_program text references public.hifz_programs (code),
  add column enrollment_id uuid references public.enrollments (id) on delete set null;

create table public.exam_committee (
  exam_id uuid not null references public.exams (id) on delete cascade,
  user_id uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  primary key (exam_id, user_id)
);
create index exam_committee_user_idx on public.exam_committee (user_id);
create trigger trg_audit after insert or update or delete on public.exam_committee for each row execute function private.audit_row();
alter table public.exam_committee enable row level security;
alter table public.exam_committee force row level security;

-- البرنامج والتاريخ لا يتغيران بعد الإنشاء
create or replace function private.exams_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.kind <> old.kind or new.template_id <> old.template_id or new.template_snapshot <> old.template_snapshot
     or new.center_id <> old.center_id or new.circle_id is distinct from old.circle_id
     or (new.examiner_id <> old.examiner_id and old.status <> 'pending_approval')
     or new.scope_start_idx is distinct from old.scope_start_idx or new.scope_end_idx is distinct from old.scope_end_idx
     or new.program is distinct from old.program or new.exam_date is distinct from old.exam_date then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_core_fields_are_immutable'));
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------- الوصول
-- عضو اللجنة ما دام عضواً نشطاً في مركز الاختبار (من خرج من المركز يفقد الرصد والقراءة)
create function private.is_exam_committee(p_exam uuid, p_center uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.exam_committee c where c.exam_id = p_exam and c.user_id = p_user)
     and exists (select 1 from public.center_memberships m where m.user_id = p_user and m.center_id = p_center and m.active)
$$;

-- من يرصد: صلاحية exams.score، أو المختبِر المعيَّن، أو عضو في لجنة الاختبار
create function private.can_score_exam(p_exam uuid, p_actor uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_actor is not null and private.actor_ok(p_actor) and exists (
    select 1 from public.exams e
    where e.id = p_exam and (
      (p_actor = (select auth.uid()) and private.has_permission('exams.score', e.center_id, private.exam_qualifier(e.kind)))
      or e.examiner_id = p_actor
      or private.is_exam_committee(e.id, e.center_id, p_actor)))
$$;

create or replace function private.exam_staff_access(p_exam uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.exams e
    where e.id = p_exam and (
      private.has_permission('exams.read', e.center_id)
      or e.examiner_id = (select auth.uid())
      or (e.circle_id is not null and private.teaches_circle_for((select auth.uid()), e.circle_id))
      or private.is_exam_committee(e.id, e.center_id, (select auth.uid()))))
$$;

create policy exam_committee_select on public.exam_committee for select to authenticated using (private.exam_staff_access(exam_id));
grant select on public.exam_committee to authenticated;

-- ---------------------------------------------------------------- قالب البرنامج (الإدارة)
-- p_grade_bands = null يزيل الاختبار عن البرنامج؛ وإلا يُنشأ إصدار جديد للقالب «program:<code>» ويُربط به
create function private.set_program_exam_template(p_code text, p_pass_mark numeric, p_grade_bands jsonb) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  h public.hifz_programs;
  t public.evaluation_templates;
  v_name text := 'program:' || p_code;
  v_version int;
begin
  perform private.require_perm('settings.manage', null);
  select * into h from public.hifz_programs where code = p_code for update;
  if not found then perform private.raise_error('not_found'); end if;
  if p_grade_bands is null then
    update public.hifz_programs set exam_template_id = null, has_exam = false where code = p_code;
    return null;
  end if;
  if p_pass_mark is null or p_pass_mark < 0 or p_pass_mark > 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('pass_mark')));
  end if;
  select max(version) into v_version from public.evaluation_templates where name = v_name;
  update public.evaluation_templates set active = false where name = v_name and active;
  insert into public.evaluation_templates (name, kind, version, criteria, grade_bands)
  values (v_name, 'program_final', coalesce(v_version, 0) + 1,
          jsonb_build_object('items', jsonb_build_array(jsonb_build_object('key', 'mark', 'label', 'الدرجة', 'weight', 100, 'max', 100)),
                             'penalties', jsonb_build_object('mistake', 0, 'hesitation', 0), 'pass_mark', p_pass_mark),
          p_grade_bands)
  returning * into t;
  update public.hifz_programs set exam_template_id = t.id, has_exam = true, exam_pass_mark = p_pass_mark where code = p_code;
  return t.id;
end
$$;

-- ---------------------------------------------------------------- إنشاء اختبار البرنامج
-- p_candidates: [{student_id, next_program}]
create function private.create_program_exam(p_circle uuid, p_title text, p_candidates jsonb, p_committee uuid[], p_exam_date date, p_client_op_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  h public.hifz_programs;
  t public.evaluation_templates;
  e public.exams;
  it jsonb;
  v_student uuid;
  v_next text;
  v_prog text;
  v_program text;
  v_students uuid[] := '{}';
  v_nexts text[] := '{}';
  v_enr uuid;
  v_enrs uuid[] := '{}';
  v_start date;
  v_today date;
  v_date date;
  v_u uuid;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('exams.create', c.center_id, 'hifz')
          or (private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, p_circle))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  if p_client_op_id is not null then
    select * into e from public.exams where created_by = v_actor and client_op_id = p_client_op_id;
    if found then
      return to_jsonb(e) || jsonb_build_object('candidates', (select count(*) from public.exam_candidates x where x.exam_id = e.id));
    end if;
  end if;
  if c.type <> 'hifz' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_kind_circle_type_mismatch'));
  end if;
  if p_title is null or char_length(btrim(p_title)) not between 2 and 160 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end if;

  -- اللجنة: معلم أو أكثر من أعضاء المركز النشطين (والمنشئ منهم إن شاء)
  if p_committee is null or cardinality(p_committee) = 0 or cardinality(p_committee) > 20 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('committee'), 'reason', 'committee_required'));
  end if;
  if exists (select 1 from unnest(p_committee) u where u is null or not exists (
               select 1 from public.center_memberships m
                where m.user_id = u and m.center_id = c.center_id and m.active and private.actor_ok(u))) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'committee_not_in_center'));
  end if;
  -- معلمو المركز وحدهم (والمنشئ وإن كان بدور آخر)
  if exists (select 1 from unnest(p_committee) u where u <> v_actor and not exists (
               select 1 from public.center_memberships m
                where m.user_id = u and m.center_id = c.center_id and m.active and m.role = 'teacher')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'committee_not_teacher'));
  end if;

  -- تاريخ الاختبار: لا مستقبل، وما قبل الشهر الجاري للإدارة (كـ D250)، ولا قبل بدء تسجيل أي مختبَر
  v_today := private.center_today(c.center_id);
  v_date := coalesce(p_exam_date, v_today);
  if v_date > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('exam_date'), 'reason', 'exam_date_future'));
  end if;
  if v_date < date_trunc('month', v_today)::date and not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage', 'reason', 'backdated_exam'));
  end if;

  -- المختبَرون: مسجَّلون الآن في الحلقة، كلهم في البرنامج نفسه
  if p_candidates is null or jsonb_typeof(p_candidates) <> 'array' or jsonb_array_length(p_candidates) not between 1 and 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('candidates'), 'reason', 'candidates_invalid'));
  end if;
  for it in select * from jsonb_array_elements(p_candidates) loop
    begin
      v_student := (it ->> 'student_id')::uuid;
      v_next := nullif(btrim(it ->> 'next_program'), '');
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('candidates'), 'reason', 'candidates_invalid'));
    end;
    select en.id, en.program, en.start_date into v_enr, v_prog, v_start from public.enrollments en
     where en.circle_id = p_circle and en.student_id = v_student and en.status = 'active' limit 1;
    if not found or v_student = any (v_students) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('candidates'), 'reason', 'candidates_invalid'));
    end if;
    if v_start > v_date then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('exam_date'), 'reason', 'before_enrollment'));
    end if;
    -- شهادة «إنهاء برنامج» معلّقة: لا اختبار جديد حتى تُحسم، فلا يصطدم رفضها بنجاح لاحق
    if exists (select 1 from public.certificates ce where ce.student_id = v_student
               and ce.template_snapshot ->> 'kind' = 'program_completion' and ce.status in ('pending_center', 'pending_signatures')) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_certificate_pending'));
    end if;
    if v_program is null then
      v_program := v_prog;
    elsif v_prog is distinct from v_program then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'candidates_mixed_programs'));
    end if;
    if v_next is null or v_next = v_prog or not (v_next = any (c.programs))
       or not exists (select 1 from public.hifz_programs x where x.code = v_next and x.active) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('next_program'), 'reason', 'next_program_invalid'));
    end if;
    v_students := v_students || v_student;
    v_nexts := v_nexts || v_next;
    v_enrs := v_enrs || v_enr;
  end loop;

  select * into h from public.hifz_programs where code = v_program;
  if not found or h.exam_template_id is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_has_no_exam'));
  end if;
  select * into t from public.evaluation_templates where id = h.exam_template_id;

  insert into public.exams (title, kind, template_id, template_snapshot, circle_id, center_id, examiner_id, client_op_id, status, program, exam_date)
  values (btrim(p_title), 'program_final', t.id,
          jsonb_build_object('name', t.name, 'version', t.version, 'kind', t.kind, 'criteria', t.criteria, 'grade_bands', t.grade_bands),
          p_circle, c.center_id, v_actor, p_client_op_id, 'scoring', v_program, v_date)
  returning * into e;
  insert into public.exam_candidates (exam_id, student_id, next_program, enrollment_id)
  select e.id, s, n, en from unnest(v_students, v_nexts, v_enrs) x(s, n, en);
  insert into public.exam_committee (exam_id, user_id) select distinct e.id, u from unnest(p_committee) u;
  -- إشعار أعضاء اللجنة (عدا المنشئ)
  for v_u in select distinct u from unnest(p_committee) u where u <> v_actor loop
    perform private.notify(v_u, 'program_exam_assigned', 'أُضفت إلى لجنة اختبار', e.title, '/exams/' || e.id, 'exam', e.id);
  end loop;
  return to_jsonb(e) || jsonb_build_object('candidates', cardinality(v_students));
end
$$;

-- ---------------------------------------------------------------- الرصد: يشمل اللجنة، واختبار البرنامج بالدرجة وحدها
create or replace function private.submit_exam_scores(p_exam uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
  it jsonb;
  v_student uuid;
  v_calc jsonb;
  v_mistakes int;
  v_hes int;
  v_op uuid;
  v_base int;
  r public.exam_results;
  v_out jsonb := '[]';
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_score_exam(e.id, v_actor) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.score'));
  end if;
  if e.status <> 'scoring' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_scoring'));
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'max', 500));
  end if;

  for it in select * from jsonb_array_elements(p_items) loop
    begin
      v_student := (it ->> 'student_id')::uuid;
      v_op := nullif(it ->> 'client_op_id', '')::uuid;
      v_base := nullif(it ->> 'base_version', '')::int;
      v_mistakes := coalesce((it ->> 'mistakes')::int, 0);
      v_hes := coalesce((it ->> 'hesitations')::int, 0);
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'reason', 'scores_invalid'));
    end;
    if v_mistakes not between 0 and 1000 or v_hes not between 0 and 1000 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('mistakes', 'hesitations'), 'reason', 'scores_invalid'));
    end if;
    -- اختبار البرنامج: الدرجة من 100 وحدها
    if e.kind = 'program_final' and (v_mistakes <> 0 or v_hes <> 0) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scores'), 'reason', 'scores_invalid'));
    end if;
    if not exists (select 1 from public.exam_candidates c where c.exam_id = e.id and c.student_id = v_student) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_not_candidate'));
    end if;
    -- إعادة الإرسال بنفس المعرّف ترجع السجل الأصلي
    if v_op is not null then
      select * into r from public.exam_results where entered_by = v_actor and client_op_id = v_op;
      if found then
        v_out := v_out || jsonb_build_array(to_jsonb(r));
        continue;
      end if;
    end if;
    v_calc := private.compute_exam_result(e.template_snapshot, it -> 'scores', v_mistakes, v_hes);

    select * into r from public.exam_results where exam_id = e.id and student_id = v_student for update;
    if found then
      if v_base is not null and v_base <> r.version then
        perform private.raise_error('stale_version', jsonb_build_object('student_id', v_student));
      end if;
      update public.exam_results set
        scores = it -> 'scores', mistakes = v_mistakes, hesitations = v_hes,
        total = (v_calc ->> 'total')::numeric, grade = v_calc ->> 'grade', passed = (v_calc ->> 'passed')::boolean,
        notes = nullif(btrim(it ->> 'notes'), ''), entered_by = v_actor, client_op_id = coalesce(v_op, client_op_id)
      where id = r.id returning * into r;
    else
      insert into public.exam_results (exam_id, student_id, center_id, scores, mistakes, hesitations, total, grade, passed, notes, entered_by, client_op_id)
      values (e.id, v_student, e.center_id, it -> 'scores', v_mistakes, v_hes, (v_calc ->> 'total')::numeric, v_calc ->> 'grade',
              (v_calc ->> 'passed')::boolean, nullif(btrim(it ->> 'notes'), ''), v_actor, v_op)
      returning * into r;
    end if;
    v_out := v_out || jsonb_build_array(to_jsonb(r));
  end loop;
  return v_out;
end
$$;

-- «بانتظار رصدي»: يشمل اختبارات اللجنة، ومعها البرنامج (ولقطة التطبيق دون اتصال تبنى عليها)
create or replace function private.my_exams_to_score(p_limit int, p_cursor text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 100);
  v_at timestamptz;
  v_id uuid;
  v_rows jsonb;
  v_n int;
begin
  if v_actor is null or not private.actor_ok(v_actor) then perform private.raise_error('unauthenticated'); end if;
  if p_cursor is not null then
    begin
      v_at := split_part(p_cursor, '|', 1)::timestamptz;
      v_id := split_part(p_cursor, '|', 2)::uuid;
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('cursor')));
    end;
  end if;
  with x as (
    select e.*, coalesce(e.scheduled_at, e.created_at) as k
      from public.exams e
     where e.status = 'scoring'
       and private.can_score_exam(e.id, v_actor)
       and (p_cursor is null or (coalesce(e.scheduled_at, e.created_at), e.id) > (v_at, v_id))
     order by coalesce(e.scheduled_at, e.created_at), e.id
     limit v_limit + 1)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'title', x.title, 'kind', x.kind, 'status', x.status, 'scheduled_at', x.scheduled_at,
           'program', x.program, 'exam_date', x.exam_date,
           'circle', (select jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type) from public.circles c where c.id = x.circle_id),
           'candidates', (select count(*) from public.exam_candidates ec where ec.exam_id = x.id),
           'scored', (select count(*) from public.exam_results r where r.exam_id = x.id),
           'cursor', to_char(x.k at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') || '|' || x.id) order by x.k, x.id), '[]'),
         count(*)
    into v_rows, v_n from x;
  if v_n > v_limit then
    v_rows := v_rows - v_limit;
    return jsonb_build_object('items', v_rows, 'next_cursor', v_rows -> (v_limit - 1) ->> 'cursor');
  end if;
  return jsonb_build_object('items', v_rows, 'next_cursor', null);
end
$$;

-- ---------------------------------------------------------------- D250 متوقف: اللجنة تحل محله
create or replace function private.record_program_exam(p_enrollment uuid, p_mark numeric, p_exam_date date, p_next_program text, p_notes text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_exam_replaced_by_committee'));
  return null;
end
$$;

-- تعليم «له اختبار نهائي» (D250) متوقف: قالب البرنامج (set_program_exam_template) هو المصدر
create or replace function private.set_program_exam(p_code text, p_has_exam boolean, p_pass_mark numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_exam_replaced_by_committee'));
  return null;
end
$$;

-- ---------------------------------------------------------------- الأغلفة والامتيازات
create function public.set_program_exam_template(p_code text, p_pass_mark numeric, p_grade_bands jsonb) returns uuid
language sql security invoker set search_path = '' as $$ select private.set_program_exam_template(p_code, p_pass_mark, p_grade_bands) $$;
create function public.create_program_exam(p_circle uuid, p_title text, p_candidates jsonb, p_committee uuid[],
                                           p_exam_date date default null, p_client_op_id uuid default null) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.create_program_exam(p_circle, p_title, p_candidates, p_committee, p_exam_date, p_client_op_id) $$;

-- أداتا الصلاحية تُستدعيان من دوال security definer وحدها
revoke all on function private.can_score_exam(uuid, uuid), private.is_exam_committee(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function private.set_program_exam_template(text, numeric, jsonb),
  private.create_program_exam(uuid, text, jsonb, uuid[], date, uuid),
  public.set_program_exam_template(text, numeric, jsonb), public.create_program_exam(uuid, text, jsonb, uuid[], date, uuid)
  from public, anon;
grant execute on function private.set_program_exam_template(text, numeric, jsonb),
  private.create_program_exam(uuid, text, jsonb, uuid[], date, uuid),
  public.set_program_exam_template(text, numeric, jsonb), public.create_program_exam(uuid, text, jsonb, uuid[], date, uuid)
  to authenticated;

-- ================================================================ إرسال الكشف والاعتماد على مستويين (spec/107 §3، §4)
-- الناجح: فترة برنامج من تاريخ الاختبار (D237) وشهادة «إنهاء برنامج» بانتظار مشرف المركز (pending_center)،
-- ثم الإدارة (approve_certificates القائمة). الرفض في أي مستوى يعيد الطالب إلى البرنامج المختبَر.

alter table public.certificates drop constraint certificates_status_check;
alter table public.certificates add constraint certificates_status_check
  check (status in ('pending_center', 'pending_signatures', 'rendering', 'issued', 'rejected', 'revoked'));
alter table public.certificates
  add column center_approved_by uuid references public.profiles (id),
  add column center_approved_at timestamptz;
alter table public.certificate_templates drop constraint certificate_templates_kind_check;
alter table public.certificate_templates add constraint certificate_templates_kind_check
  check (kind in ('course_completion', 'khatm', 'juz_pass', 'honor', 'ijazah', 'program_completion'));
alter table public.exam_results add column cert_rejected boolean not null default false;
-- فترة كانت تبدأ يوم الاختبار فاستبدلها النجاح: تُستعاد عند الرفض بدل الحذف
alter table public.exam_candidates
  add column had_period boolean not null default false,
  add column replaced_program text references public.hifz_programs (code);

insert into public.certificate_templates (name, kind, title, body, active)
values ('شهادة إنهاء برنامج', 'program_completion', 'شهادة إنهاء برنامج',
        'تشهد أكاديمية سفراء القرآن بأن {student_word} {student} قد {completed} برنامج {program} في {center} وقد {passed} اختبار لجنة مختصة ثم {got} على تقدير {grade}.',
        true);

-- الطالب وولي الأمر: نتائج اختبار البرنامج بعد أن تفرغ الإدارة من كشفه (لا شهادة بانتظار المشرف أو الإدارة)
create or replace function private.exam_family_access(p_exam uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.exams e
    join public.exam_candidates c on c.exam_id = e.id and c.student_id = p_student
    join public.students s on s.id = c.student_id
    where e.id = p_exam and e.status = 'approved'
      and (e.kind <> 'program_final' or not exists (
            select 1 from public.certificates ce where ce.related_entity_type = 'exam' and ce.related_entity_id = e.id
               and ce.status in ('pending_center', 'pending_signatures')))
      and (s.profile_id = (select auth.uid())
           or exists (select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = (select auth.uid()))))
$$;

-- إشعار «اعتُمدت النتيجة» للأسرة لا يُرسل لاختبار البرنامج عند اعتماد المشرف (الإدارة بعده)
do $do$
declare v_def text; v_new text;
begin
  v_def := pg_get_functiondef('private.exam_notify()'::regprocedure);
  v_new := replace(v_def, $q$if tg_op = 'UPDATE' and new.status = 'approved' and old.status is distinct from 'approved' then$q$,
                          $q$if tg_op = 'UPDATE' and new.status = 'approved' and old.status is distinct from 'approved' and new.kind <> 'program_final' then$q$);
  if v_new = v_def then raise exception 'exam_notify approved branch not found'; end if;
  execute v_new;
end
$do$;

-- مشرف مركز الشهادة (الدور في العضوية، بلا صلاحية جديدة)
create function private.is_center_supervisor(p_user uuid, p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_user is not null and private.actor_ok(p_user) and exists (
    select 1 from public.center_memberships m
     where m.user_id = p_user and m.center_id = p_center and m.role = 'center_supervisor' and m.active)
$$;

-- إعادة الطالب إلى البرنامج المختبَر: تُحذف الفترة التي أنشأها الاختبار وحدها (إن بقيت كما هي)
create function private.revert_program_exam_cert(p_cert uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare c public.certificates; e public.exams; ca public.exam_candidates;
begin
  select * into c from public.certificates where id = p_cert;
  if (c.template_snapshot ->> 'kind') is distinct from 'program_completion' or c.related_entity_type <> 'exam' then return; end if;
  select * into e from public.exams where id = c.related_entity_id;
  select * into ca from public.exam_candidates where exam_id = e.id and student_id = c.student_id;
  if ca.enrollment_id is not null then
    if ca.had_period then
      update public.enrollment_program_periods set program = ca.replaced_program, set_by = (select auth.uid()), set_at = now()
       where enrollment_id = ca.enrollment_id and valid_from = e.exam_date and program = ca.next_program;
    else
      delete from public.enrollment_program_periods
       where enrollment_id = ca.enrollment_id and valid_from = e.exam_date and program = ca.next_program;
    end if;
    perform private.sync_enrollment_program(ca.enrollment_id);
  end if;
  update public.exam_results set cert_rejected = true where exam_id = e.id and student_id = c.student_id;
  perform private.notify(e.examiner_id, 'program_cert_rejected', 'رُفضت شهادة إنهاء برنامج',
    coalesce(c.data_snapshot ->> 'student', '') || ' · ' || e.title || ' · ' || coalesce(c.decision_note, ''), '/exams/' || e.id, 'exam', e.id);
end
$$;

-- يُعتمد الاختبار حين لا تبقى شهادة منه بانتظار المشرف
create function private.finish_program_exam_center(p_exam uuid) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not exists (select 1 from public.certificates where related_entity_type = 'exam' and related_entity_id = p_exam and status = 'pending_center') then
    update public.exams set status = 'approved', approved_by = (select auth.uid()), approved_at = now()
     where id = p_exam and status = 'scored';
  end if;
end
$$;

-- إرسال الكشف: كل المختبَرين مرصودون
create function private.submit_program_exam(p_exam uuid, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
  t public.certificate_templates;
  r record;
  v_year smallint := extract(year from current_date)::smallint;
  v_seq int;
  v_code text;
  v_passed int := 0;
  v_failed int := 0;
  v_prog_name text;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found or e.kind <> 'program_final' then perform private.raise_error('not_found'); end if;
  if not (private.actor_ok(v_actor) and (e.examiner_id = v_actor or private.is_exam_committee(e.id, e.center_id, v_actor))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.score'));
  end if;
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'scoring' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_scoring'));
  end if;
  if exists (select 1 from public.exam_candidates c where c.exam_id = e.id
             and not exists (select 1 from public.exam_results x where x.exam_id = e.id and x.student_id = c.student_id)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'results_incomplete'));
  end if;
  select * into t from public.certificate_templates where kind = 'program_completion' and active order by updated_at desc limit 1;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_certificate_template')); end if;
  select name into v_prog_name from public.hifz_programs where code = e.program;

  update public.exams set status = 'scored' where id = e.id returning * into e;
  perform pg_advisory_xact_lock(hashtext('certificates:' || v_year));
  for r in select c.student_id, c.next_program, c.enrollment_id, x.total, x.grade, x.passed, p.full_name,
                  (select name from public.hifz_programs h where h.code = c.next_program) as next_name
             from public.exam_candidates c join public.exam_results x on x.exam_id = c.exam_id and x.student_id = c.student_id
             join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
            where c.exam_id = e.id order by p.full_name loop
    if not r.passed then v_failed := v_failed + 1; continue; end if;
    v_passed := v_passed + 1;
    if r.enrollment_id is not null then
      update public.exam_candidates ca set had_period = true, replaced_program = pp.program
        from public.enrollment_program_periods pp
       where ca.exam_id = e.id and ca.student_id = r.student_id
         and pp.enrollment_id = r.enrollment_id and pp.valid_from = e.exam_date;
      insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by)
      select en.id, e.exam_date, r.next_program, en.course_program_id, en.student_id, v_actor from public.enrollments en where en.id = r.enrollment_id
      on conflict (enrollment_id, valid_from) do update set program = excluded.program, set_by = excluded.set_by, set_at = now();
      perform private.sync_enrollment_program(r.enrollment_id);
    end if;
    select coalesce(max(seq), 0) + 1 into v_seq from public.certificates where cert_year = v_year;
    v_code := (select string_agg(substr('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567', (get_byte(b, i) % 32) + 1, 1), '')
                 from (select extensions.gen_random_bytes(26) b) rb, generate_series(0, 25) i);
    insert into public.certificates (cert_year, seq, serial, template_id, template_version, template_snapshot, student_id, center_id,
                                     related_entity_type, related_entity_id, data_snapshot, status, verify_code, requested_by)
    values (v_year, v_seq, 'SQA-' || v_year || '-' || lpad(v_seq::text, 6, '0'), t.id, t.version,
            jsonb_build_object('name', t.name, 'kind', t.kind, 'title', t.title, 'body', t.body, 'background_key', t.background_key, 'signatories', '[]'::jsonb),
            r.student_id, e.center_id, 'exam', e.id,
            jsonb_build_object('related_type', 'exam', 'exam', e.title, 'student', r.full_name, 'program', v_prog_name, 'program_code', e.program,
                               'next_program', r.next_name, 'grade', r.grade, 'score', r.total, 'exam_date', e.exam_date),
            'pending_center', v_code, v_actor)
    on conflict do nothing;
  end loop;

  -- لا ناجح: لا شيء يُعتمد، فيُعتمد الاختبار فوراً ويرى الراسبون درجاتهم
  if v_passed = 0 then
    update public.exams set status = 'approved', approved_by = v_actor, approved_at = now() where id = e.id returning * into e;
    -- إشعار exam_result (D93) مكبوت لاختبار البرنامج، فيُخطر الراسبون وأولياء أمورهم هنا مرة واحدة
    perform private.notify(u.user_id, 'exam_result', 'اعتُمدت نتيجة اختبار', e.title, '/my-results', 'exam', e.id)
       from (select s.profile_id as user_id from public.exam_results x join public.students s on s.id = x.student_id
              where x.exam_id = e.id and s.profile_id is not null
             union
             select g.guardian_id from public.exam_results x join public.guardian_students g on g.student_id = x.student_id
              where x.exam_id = e.id) u;
  end if;
  if v_passed > 0 then
    perform private.notify(m.user_id, 'program_cert_center', 'كشف اختبار برنامج بانتظار اعتمادك', e.title,
                           '/certificates?level=center', 'exam', e.id)
       from public.center_memberships m
      where m.center_id = e.center_id and m.role = 'center_supervisor' and m.active and m.user_id <> v_actor;
  end if;
  return jsonb_build_object('exam', to_jsonb(e), 'passed', v_passed, 'failed', v_failed);
end
$$;

-- المستوى الأول: مشرف مركز الشهادة يعتمد (النتيجة والشهادة معاً)
create function private.center_approve_certificates(p_certs uuid[]) returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid;
  c public.certificates;
  v_n int := 0;
  v_exams uuid[] := '{}';
  v_centers uuid[] := '{}';
  v_x uuid;
begin
  if p_certs is null or cardinality(p_certs) = 0 or cardinality(p_certs) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('certificates')));
  end if;
  foreach v_id in array p_certs loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.is_center_supervisor(v_actor, c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_center_supervisor'));
    end if;
    if c.status <> 'pending_center' then continue; end if;
    update public.certificates set status = 'pending_signatures', center_approved_by = v_actor, center_approved_at = now() where id = c.id;
    v_n := v_n + 1;
    if c.related_entity_type = 'exam' and not (c.related_entity_id = any (v_exams)) then v_exams := v_exams || c.related_entity_id; end if;
    if not (c.center_id = any (v_centers)) then v_centers := v_centers || c.center_id; end if;
  end loop;
  foreach v_x in array v_exams loop perform private.finish_program_exam_center(v_x); end loop;
  -- إشعار واحد للإدارة في كل استدعاء (لا لكل شهادة)
  foreach v_x in array v_centers loop
    perform private.notify_permitted('certificates.approve', v_x, null, 'certificate_pending',
      'كشف شهادات بانتظار موافقتك', 'اعتمده مشرف المركز', '/certificates', 'certificate', null);
  end loop;
  return v_n;
end
$$;

create function private.center_reject_certificates(p_certs uuid[], p_note text) returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid;
  c public.certificates;
  v_n int := 0;
  v_exams uuid[] := '{}';
  v_x uuid;
begin
  if char_length(btrim(coalesce(p_note, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note')));
  end if;
  foreach v_id in array coalesce(p_certs, '{}') loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.is_center_supervisor(v_actor, c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_center_supervisor'));
    end if;
    if c.status <> 'pending_center' then continue; end if;
    update public.certificates set status = 'rejected', decision_note = btrim(p_note), center_approved_by = v_actor, center_approved_at = now()
     where id = c.id;
    perform private.revert_program_exam_cert(c.id);
    v_n := v_n + 1;
    if c.related_entity_type = 'exam' and not (c.related_entity_id = any (v_exams)) then v_exams := v_exams || c.related_entity_id; end if;
  end loop;
  foreach v_x in array v_exams loop perform private.finish_program_exam_center(v_x); end loop;
  return v_n;
end
$$;

-- المستوى الثاني (القائم): الموافقة تُخطر المعلم المنشئ، والرفض يعيد الطالب إلى برنامجه
create or replace function private.approve_certificates(p_certs uuid[], p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid;
  c public.certificates;
  v_sigs jsonb;
  v_out jsonb := '[]';
  v_examiner uuid;
begin
  if p_certs is null or cardinality(p_certs) = 0 or cardinality(p_certs) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('certificates')));
  end if;
  foreach v_id in array p_certs loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.has_permission('certificates.approve', c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
    end if;
    if c.status <> 'pending_signatures' then continue; end if;
    v_sigs := private.certificate_signers(c.id, p_signatories, p_supervisor, p_teacher);
    update public.certificates set status = 'rendering', approved_by = v_actor, approved_at = now(),
           template_snapshot = template_snapshot || jsonb_build_object('signatories', v_sigs)
     where id = c.id;
    if (c.template_snapshot ->> 'kind') = 'program_completion' and c.related_entity_type = 'exam' then
      select examiner_id into v_examiner from public.exams where id = c.related_entity_id;
      perform private.notify(v_examiner, 'program_cert_issued', 'صدرت شهادة إنهاء برنامج',
        coalesce(c.data_snapshot ->> 'student', '') || ' · ' || coalesce(c.data_snapshot ->> 'program', ''),
        '/certificates/' || c.id, 'certificate', c.id);
      -- الطالب وأولياء أمره (كإشعار نتيجة D93)
      perform private.notify(u, 'program_cert_issued', 'صدرت شهادتك لإنهاء برنامج', coalesce(c.data_snapshot ->> 'program', ''),
                             '/my-certificates', 'certificate', c.id)
         from (select s.profile_id as u from public.students s where s.id = c.student_id and s.profile_id is not null
               union select g.guardian_id from public.guardian_students g where g.student_id = c.student_id) q;
    end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('id', c.id, 'signers', jsonb_array_length(v_sigs)));
  end loop;
  return v_out;
end
$$;

create or replace function private.reject_certificates(p_certs uuid[], p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; c public.certificates;
begin
  if char_length(btrim(coalesce(p_note, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note')));
  end if;
  foreach v_id in array coalesce(p_certs, '{}') loop
    select * into c from public.certificates where id = v_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.has_permission('certificates.approve', c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'certificates.approve'));
    end if;
    update public.certificates set status = 'rejected', decision_note = btrim(p_note), approved_by = (select auth.uid()), approved_at = now()
     where id = v_id and status = 'pending_signatures';
    if found then perform private.revert_program_exam_cert(v_id); end if;
  end loop;
  return jsonb_build_object('rejected', true);
end
$$;

create function public.submit_program_exam(p_exam uuid, p_expected_version int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.submit_program_exam(p_exam, p_expected_version) $$;
create function public.center_approve_certificates(p_certs uuid[]) returns int
language sql security invoker set search_path = '' as $$ select private.center_approve_certificates(p_certs) $$;
create function public.center_reject_certificates(p_certs uuid[], p_note text) returns int
language sql security invoker set search_path = '' as $$ select private.center_reject_certificates(p_certs, p_note) $$;

revoke all on function private.is_center_supervisor(uuid, uuid), private.revert_program_exam_cert(uuid), private.finish_program_exam_center(uuid)
  from public, anon, authenticated;
revoke all on function private.submit_program_exam(uuid, int), private.center_approve_certificates(uuid[]), private.center_reject_certificates(uuid[], text),
  public.submit_program_exam(uuid, int), public.center_approve_certificates(uuid[]), public.center_reject_certificates(uuid[], text)
  from public, anon;
grant execute on function private.submit_program_exam(uuid, int), private.center_approve_certificates(uuid[]), private.center_reject_certificates(uuid[], text),
  public.submit_program_exam(uuid, int), public.center_approve_certificates(uuid[]), public.center_reject_certificates(uuid[], text)
  to authenticated;
