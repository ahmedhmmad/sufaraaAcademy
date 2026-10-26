-- 4B: الاختبارات (خطة المرحلة 4، 17-phase4-plan.md §3.2): الإنشاء بقائمة مختبَرين ولقطة قالب، والحالات، والرصد بحساب الخادم،
-- والاعتماد (SoD-5)، وإعادة الفتح، ورؤية النتائج للطالب وولي الأمر بعد الاعتماد فقط. الكتابة عبر RPC حصراً.

create table public.exams (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 2 and 160),
  kind text not null check (kind in ('juz_test', 'monthly', 'recital', 'khatm', 'course_final', 'course_test')),
  template_id uuid not null references public.evaluation_templates (id),
  template_snapshot jsonb not null,
  circle_id uuid references public.circles (id),
  center_id uuid not null references public.centers (id),
  course_id uuid references public.courses (id),
  scope_start_idx smallint check (scope_start_idx between 1 and 6236),
  scope_end_idx smallint check (scope_end_idx between 1 and 6236),
  scheduled_at timestamptz,
  examiner_id uuid not null references public.profiles (id),
  status text not null default 'draft' check (status in ('draft', 'scheduled', 'scoring', 'scored', 'approved', 'reopened', 'cancelled')),
  approved_by uuid references public.profiles (id),
  approved_at timestamptz,
  client_op_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check ((scope_start_idx is null) = (scope_end_idx is null)),
  check (scope_start_idx is null or scope_start_idx <= scope_end_idx),
  check (approved_by is null or approved_by <> examiner_id),
  check ((status = 'approved') = (approved_by is not null))
);
create index exams_center_idx on public.exams (center_id, updated_at);
create index exams_circle_idx on public.exams (circle_id) where circle_id is not null;
create index exams_examiner_idx on public.exams (examiner_id);
create unique index exams_op on public.exams (created_by, client_op_id) where client_op_id is not null;
create trigger trg_stamp before insert or update on public.exams for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.exams for each row execute function private.audit_row();

-- ما لا يتغير بعد الإنشاء
create function private.exams_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.kind <> old.kind or new.template_id <> old.template_id or new.template_snapshot <> old.template_snapshot
     or new.center_id <> old.center_id or new.circle_id is distinct from old.circle_id or new.examiner_id <> old.examiner_id
     or new.scope_start_idx is distinct from old.scope_start_idx or new.scope_end_idx is distinct from old.scope_end_idx then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_core_fields_are_immutable'));
  end if;
  return new;
end
$$;
create trigger trg_exams_immutable before update on public.exams for each row execute function private.exams_immutable();

create table public.exam_candidates (
  exam_id uuid not null references public.exams (id),
  student_id uuid not null references public.students (id),
  created_at timestamptz not null default now(),
  primary key (exam_id, student_id)
);
create index exam_candidates_student_idx on public.exam_candidates (student_id);

create table public.exam_results (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exams (id),
  student_id uuid not null references public.students (id),
  center_id uuid not null references public.centers (id),
  scores jsonb not null,
  mistakes int not null default 0 check (mistakes between 0 and 1000),
  hesitations int not null default 0 check (hesitations between 0 and 1000),
  total numeric(5, 2) not null check (total between 0 and 100),
  grade text not null,
  passed boolean not null,
  notes text check (char_length(notes) <= 1000),
  entered_by uuid not null,
  client_op_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (exam_id, student_id)
);
create index exam_results_center_idx on public.exam_results (center_id, updated_at);
create index exam_results_student_idx on public.exam_results (student_id);
-- المعرّف الأخير لمن رصد النتيجة (يُحدَّث عند إعادة الرصد): إعادة إرسال آخر عملية ترجع السجل نفسه
create unique index exam_results_op on public.exam_results (entered_by, client_op_id) where client_op_id is not null;
create trigger trg_stamp before insert or update on public.exam_results for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.exam_results for each row execute function private.audit_row();

create table public.exam_reopen_log (
  id bigint generated always as identity primary key,
  exam_id uuid not null references public.exams (id),
  center_id uuid not null,
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  by_user uuid not null,
  at timestamptz not null default now()
);
create index exam_reopen_log_exam_idx on public.exam_reopen_log (exam_id);

-- ---------------------------------------------------------------- الوصول (للقراءة)
-- طاقم: صلاحية exams.read على المركز، أو المختبِر المعيَّن، أو معلم حلقة الاختبار
create function private.exam_staff_access(p_exam uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.exams e
    where e.id = p_exam and (
      private.has_permission('exams.read', e.center_id)
      or e.examiner_id = (select auth.uid())
      or (e.circle_id is not null and private.teaches_circle_for((select auth.uid()), e.circle_id))))
$$;

-- طالب أو ولي أمر: بعد الاعتماد فقط، ولنفسه أو لأبنائه فقط (BR-3.4، E4)
create function private.exam_family_access(p_exam uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.exams e
    join public.exam_candidates c on c.exam_id = e.id and c.student_id = p_student
    join public.students s on s.id = c.student_id
    where e.id = p_exam and e.status = 'approved' and (
      s.profile_id = (select auth.uid())
      or exists (select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = (select auth.uid()))))
$$;

create function private.can_read_exam(p_exam uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.exam_staff_access(p_exam)
    or exists (select 1 from public.exam_candidates c where c.exam_id = p_exam and private.exam_family_access(p_exam, c.student_id))
$$;

alter table public.exams enable row level security;
alter table public.exam_candidates enable row level security;
alter table public.exam_results enable row level security;
alter table public.exam_reopen_log enable row level security;
alter table public.exams force row level security;
alter table public.exam_candidates force row level security;
alter table public.exam_results force row level security;
alter table public.exam_reopen_log force row level security;

create policy exams_select on public.exams for select to authenticated using (private.can_read_exam(id));
create policy exam_candidates_select on public.exam_candidates for select to authenticated
  using (private.exam_staff_access(exam_id) or private.exam_family_access(exam_id, student_id));
create policy exam_results_select on public.exam_results for select to authenticated
  using (private.exam_staff_access(exam_id) or private.exam_family_access(exam_id, student_id));
create policy exam_reopen_log_select on public.exam_reopen_log for select to authenticated
  using (private.exam_staff_access(exam_id));
grant select on public.exams, public.exam_candidates, public.exam_results, public.exam_reopen_log to authenticated;

-- ---------------------------------------------------------------- الحساب في الخادم فقط (BR-3.3)
-- total = clamp(Σ weight × score/max − Σ penalties, 0, 100) ثم تقريب لمنزلتين (نصف للأعلى)؛ grade من التقديرات؛ passed = total ≥ pass_mark
create function private.compute_exam_result(p_snapshot jsonb, p_scores jsonb, p_mistakes int, p_hesitations int) returns jsonb
language plpgsql immutable set search_path = ''
as $$
declare
  it jsonb;
  v_key text;
  v_keys text[] := '{}';
  v_score numeric;
  v_sum numeric := 0;
  v_pen numeric;
  v_total numeric;
  v_grade text;
  v_crit jsonb := p_snapshot -> 'criteria';
begin
  if jsonb_typeof(p_scores) <> 'object' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scores'), 'reason', 'scores_invalid'));
  end if;
  for it in select * from jsonb_array_elements(v_crit -> 'items') loop
    v_key := it ->> 'key';
    if jsonb_typeof(p_scores -> v_key) is distinct from 'number' then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scores'), 'reason', 'scores_invalid'));
    end if;
    v_score := (p_scores ->> v_key)::numeric;
    if v_score < 0 or v_score > (it ->> 'max')::numeric then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scores'), 'reason', 'score_out_of_range'));
    end if;
    v_sum := v_sum + (it ->> 'weight')::numeric * v_score / (it ->> 'max')::numeric;
    v_keys := v_keys || v_key;
  end loop;
  for v_key in select jsonb_object_keys(p_scores) loop
    if not (v_key = any (v_keys)) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scores'), 'reason', 'scores_invalid'));
    end if;
  end loop;
  v_pen := coalesce(p_mistakes, 0) * coalesce((v_crit -> 'penalties' ->> 'mistake')::numeric, 0)
         + coalesce(p_hesitations, 0) * coalesce((v_crit -> 'penalties' ->> 'hesitation')::numeric, 0);
  v_total := round(least(greatest(v_sum - v_pen, 0), 100), 2);
  select b ->> 'label' into v_grade from jsonb_array_elements(p_snapshot -> 'grade_bands') b
  where (b ->> 'min')::numeric <= v_total order by (b ->> 'min')::numeric desc limit 1;
  return jsonb_build_object('total', v_total, 'grade', v_grade, 'passed', v_total >= (v_crit ->> 'pass_mark')::numeric);
end
$$;

-- ---------------------------------------------------------------- أدوات الصلاحية
create function private.exam_qualifier(p_kind text) returns text
language sql immutable set search_path = ''
as $$ select case when p_kind like 'course%' then 'course' else 'hifz' end $$;

-- ---------------------------------------------------------------- RPC
-- إنشاء اختبار: p_circle (قائمة المختبَرين = المسجَّلون الآن) أو p_center مع p_candidates صريحة
create function private.create_exam(
  p_title text, p_kind text, p_template_id uuid, p_circle uuid, p_center uuid, p_candidates uuid[],
  p_scope_start int, p_scope_end int, p_scheduled_at timestamptz, p_examiner uuid, p_client_op_id uuid
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  t public.evaluation_templates;
  e public.exams;
  v_center uuid;
  v_course uuid;
  v_students uuid[];
begin
  if p_kind is null or p_kind not in ('juz_test', 'monthly', 'recital', 'khatm', 'course_final', 'course_test') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  if (p_circle is null) = (p_center is null) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('circle', 'center')));
  end if;
  if p_circle is not null then
    select * into c from public.circles where id = p_circle;
    if not found then perform private.raise_error('not_found'); end if;
    v_center := c.center_id;
    if (c.type = 'course') <> (p_kind like 'course%') then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_kind_circle_type_mismatch'));
    end if;
    select id into v_course from public.courses where circle_id = c.id;
  else
    v_center := p_center;
    if not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
  end if;
  perform private.require_perm('exams.create', v_center, private.exam_qualifier(p_kind));

  if p_client_op_id is not null then
    select * into e from public.exams where created_by = v_actor and client_op_id = p_client_op_id;
    if found then return to_jsonb(e); end if;
  end if;

  select * into t from public.evaluation_templates where id = p_template_id;
  if not found then perform private.raise_error('not_found'); end if;
  if not t.active then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_inactive')); end if;
  if (t.kind like 'course%') <> (p_kind like 'course%') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_kind_mismatch'));
  end if;
  if p_examiner is null or not (
       exists (select 1 from public.center_memberships m where m.user_id = p_examiner and m.center_id = v_center and m.active)
       or exists (select 1 from public.user_global_roles r where r.user_id = p_examiner)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'examiner_not_in_center'));
  end if;
  if p_title is null or char_length(btrim(p_title)) not between 2 and 160 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end if;
  if (p_scope_start is null) <> (p_scope_end is null) or (p_scope_start is not null and (p_scope_start not between 1 and 6236 or p_scope_end not between p_scope_start and 6236)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scope')));
  end if;

  -- قائمة المختبَرين
  if p_circle is not null then
    select coalesce(array_agg(e2.student_id), '{}') into v_students from public.enrollments e2
    where e2.circle_id = p_circle and e2.status = 'active';
  else
    v_students := coalesce(p_candidates, '{}');
    if cardinality(v_students) = 0 or exists (
         select 1 from unnest(v_students) s where not exists (select 1 from public.students st where st.id = s and st.home_center_id = v_center and st.status = 'active')) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('candidates'), 'reason', 'candidates_invalid'));
    end if;
  end if;

  insert into public.exams (title, kind, template_id, template_snapshot, circle_id, center_id, course_id, scope_start_idx, scope_end_idx,
                            scheduled_at, examiner_id, client_op_id)
  values (btrim(p_title), p_kind, t.id,
          jsonb_build_object('name', t.name, 'version', t.version, 'kind', t.kind, 'criteria', t.criteria, 'grade_bands', t.grade_bands),
          p_circle, v_center, v_course, p_scope_start, p_scope_end, p_scheduled_at, p_examiner, p_client_op_id)
  returning * into e;
  insert into public.exam_candidates (exam_id, student_id) select e.id, s from unnest(v_students) s;
  return to_jsonb(e) || jsonb_build_object('candidates', cardinality(v_students));
end
$$;

-- تعديل قائمة المختبَرين: في المسودة أو الجدولة فقط
create function private.set_exam_candidates(p_exam uuid, p_candidates uuid[], p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.exams;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('exams.create', e.center_id, private.exam_qualifier(e.kind));
  perform private.check_version(p_expected_version, e.version);
  if e.status not in ('draft', 'scheduled') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'candidates_locked'));
  end if;
  if p_candidates is null or cardinality(p_candidates) = 0 or exists (
       select 1 from unnest(p_candidates) s where not exists (select 1 from public.students st where st.id = s and st.home_center_id = e.center_id and st.status = 'active')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('candidates'), 'reason', 'candidates_invalid'));
  end if;
  delete from public.exam_candidates where exam_id = e.id;
  insert into public.exam_candidates (exam_id, student_id) select e.id, s from unnest(p_candidates) s;
  update public.exams set updated_at = now() where id = e.id returning * into e;
  return to_jsonb(e) || jsonb_build_object('candidates', cardinality(p_candidates));
end
$$;

create function private.set_exam_status(p_exam uuid, p_status text, p_scheduled_at timestamptz, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.exams;
  v_ok boolean;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('exams.create', e.center_id, private.exam_qualifier(e.kind));
  perform private.check_version(p_expected_version, e.version);
  v_ok := (e.status, p_status) in (('draft', 'scheduled'), ('scheduled', 'scoring'), ('scoring', 'scored'), ('draft', 'cancelled'), ('reopened', 'scoring'));
  if not v_ok then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'invalid_transition', 'from', e.status, 'to', p_status));
  end if;
  if p_status = 'scheduled' then
    if coalesce(p_scheduled_at, e.scheduled_at) is null then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('scheduled_at'), 'reason', 'scheduled_at_required'));
    end if;
    if not exists (select 1 from public.exam_candidates where exam_id = e.id) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_candidates'));
    end if;
  end if;
  if p_status = 'scored' and exists (
       select 1 from public.exam_candidates c where c.exam_id = e.id
         and not exists (select 1 from public.exam_results r where r.exam_id = e.id and r.student_id = c.student_id)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'results_incomplete'));
  end if;
  update public.exams set status = p_status, scheduled_at = coalesce(p_scheduled_at, scheduled_at) where id = e.id returning * into e;
  return to_jsonb(e);
end
$$;

-- رصد الدرجات (دفعة): الحساب في الخادم فقط، وأي total/grade/passed من العميل تُتجاهل
-- p_items: [{student_id, scores{key:number}, mistakes?, hesitations?, notes?, client_op_id?, base_version?}]
create function private.submit_exam_scores(p_exam uuid, p_items jsonb) returns jsonb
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
  if not (
       private.has_permission('exams.score', e.center_id, private.exam_qualifier(e.kind))
       or (private.actor_ok(v_actor) and (e.examiner_id = v_actor or (e.circle_id is not null and private.teaches_circle_for(v_actor, e.circle_id))))) then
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

create function private.approve_exam(p_exam uuid, p_expected_version int) returns jsonb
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
  -- SoD-5: لا يعتمد المختبِر ولا من رصد أي نتيجة
  if e.examiner_id = v_actor or exists (select 1 from public.exam_results r where r.exam_id = e.id and r.entered_by = v_actor) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_scorer_cannot_approve', 'permission', 'exams.approve'));
  end if;
  if exists (select 1 from public.exam_candidates c where c.exam_id = e.id
             and not exists (select 1 from public.exam_results r where r.exam_id = e.id and r.student_id = c.student_id)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'results_incomplete'));
  end if;
  update public.exams set status = 'approved', approved_by = v_actor, approved_at = now() where id = e.id returning * into e;
  return to_jsonb(e);
end
$$;

create function private.reopen_exam(p_exam uuid, p_reason text, p_expected_version int) returns jsonb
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
  return to_jsonb(e);
end
$$;

-- ورقة الرصد: الاختبار والقالب والمختبَرون مع نتائجهم (للطاقم فقط)
create function private.get_exam_scoring_sheet(p_exam uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.exams;
begin
  select * into e from public.exams where id = p_exam;
  if not found or not private.exam_staff_access(p_exam) then
    perform private.raise_error('not_found');
  end if;
  return jsonb_build_object(
    'exam', to_jsonb(e),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'name', p.full_name,
        'result', (select to_jsonb(r) from public.exam_results r where r.exam_id = e.id and r.student_id = s.id)) order by p.full_name), '[]')
      from public.exam_candidates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
      where c.exam_id = e.id));
end
$$;

-- ---------------------------------------------------------------- الأغلفة العامة (SECURITY INVOKER)
create function public.create_exam(
  p_title text, p_kind text, p_template_id uuid, p_examiner uuid, p_circle uuid default null, p_center uuid default null,
  p_candidates uuid[] default null, p_scope_start int default null, p_scope_end int default null,
  p_scheduled_at timestamptz default null, p_client_op_id uuid default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.create_exam(p_title, p_kind, p_template_id, p_circle, p_center, p_candidates, p_scope_start, p_scope_end, p_scheduled_at, p_examiner, p_client_op_id) $$;
create function public.set_exam_candidates(p_exam uuid, p_candidates uuid[], p_expected_version int)
returns jsonb language sql security invoker set search_path = '' as $$ select private.set_exam_candidates(p_exam, p_candidates, p_expected_version) $$;
create function public.set_exam_status(p_exam uuid, p_status text, p_expected_version int, p_scheduled_at timestamptz default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.set_exam_status(p_exam, p_status, p_scheduled_at, p_expected_version) $$;
create function public.submit_exam_scores(p_exam uuid, p_items jsonb)
returns jsonb language sql security invoker set search_path = '' as $$ select private.submit_exam_scores(p_exam, p_items) $$;
create function public.approve_exam(p_exam uuid, p_expected_version int)
returns jsonb language sql security invoker set search_path = '' as $$ select private.approve_exam(p_exam, p_expected_version) $$;
create function public.reopen_exam(p_exam uuid, p_reason text, p_expected_version int)
returns jsonb language sql security invoker set search_path = '' as $$ select private.reopen_exam(p_exam, p_reason, p_expected_version) $$;
create function public.get_exam_scoring_sheet(p_exam uuid)
returns jsonb language sql security invoker set search_path = '' as $$ select private.get_exam_scoring_sheet(p_exam) $$;

-- ---------------------------------------------------------------- الامتيازات
revoke all on function
  private.exams_immutable(), private.exam_staff_access(uuid), private.exam_family_access(uuid, uuid), private.can_read_exam(uuid),
  private.compute_exam_result(jsonb, jsonb, int, int), private.exam_qualifier(text),
  private.create_exam(text, text, uuid, uuid, uuid, uuid[], int, int, timestamptz, uuid, uuid),
  private.set_exam_candidates(uuid, uuid[], int), private.set_exam_status(uuid, text, timestamptz, int),
  private.submit_exam_scores(uuid, jsonb), private.approve_exam(uuid, int), private.reopen_exam(uuid, text, int),
  private.get_exam_scoring_sheet(uuid),
  public.create_exam(text, text, uuid, uuid, uuid, uuid, uuid[], int, int, timestamptz, uuid),
  public.set_exam_candidates(uuid, uuid[], int), public.set_exam_status(uuid, text, int, timestamptz),
  public.submit_exam_scores(uuid, jsonb), public.approve_exam(uuid, int), public.reopen_exam(uuid, text, int),
  public.get_exam_scoring_sheet(uuid)
  from public, anon, authenticated;
-- دوال تُستدعى من سياسات RLS بصفة المستخدم
grant execute on function private.exam_staff_access(uuid), private.exam_family_access(uuid, uuid), private.can_read_exam(uuid) to authenticated;
grant execute on function
  private.create_exam(text, text, uuid, uuid, uuid, uuid[], int, int, timestamptz, uuid, uuid),
  private.set_exam_candidates(uuid, uuid[], int), private.set_exam_status(uuid, text, timestamptz, int),
  private.submit_exam_scores(uuid, jsonb), private.approve_exam(uuid, int), private.reopen_exam(uuid, text, int),
  private.get_exam_scoring_sheet(uuid),
  public.create_exam(text, text, uuid, uuid, uuid, uuid, uuid[], int, int, timestamptz, uuid),
  public.set_exam_candidates(uuid, uuid[], int), public.set_exam_status(uuid, text, int, timestamptz),
  public.submit_exam_scores(uuid, jsonb), public.approve_exam(uuid, int), public.reopen_exam(uuid, text, int),
  public.get_exam_scoring_sheet(uuid)
  to authenticated;
