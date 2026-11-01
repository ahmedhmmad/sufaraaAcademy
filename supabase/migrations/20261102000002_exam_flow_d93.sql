-- D93 (spec/26): المعلم ينشئ الاختبار باعتماد المشرف، ويرصد المشرف أو من يختاره لكل اختبار، ويعتمد المشرف النتيجة ولو رصدها (يلغي SoD-5 وBR-3.5).

alter table public.exams drop constraint exams_status_check;
alter table public.exams add constraint exams_status_check
  check (status in ('pending_approval', 'draft', 'scheduled', 'scoring', 'scored', 'approved', 'reopened', 'cancelled'));
do $do$
declare r record;
begin
  for r in select conname from pg_constraint where conrelid = 'public.exams'::regclass and contype = 'c'
            and pg_get_constraintdef(oid) like '%approved_by <> examiner_id%' loop
    execute format('alter table public.exams drop constraint %I', r.conname);
  end loop;
end
$do$;

-- المختبِر يتغير عند اعتماد المشرف فقط
create or replace function private.exams_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.kind <> old.kind or new.template_id <> old.template_id or new.template_snapshot <> old.template_snapshot
     or new.center_id <> old.center_id or new.circle_id is distinct from old.circle_id
     or (new.examiner_id <> old.examiner_id and old.status <> 'pending_approval')
     or new.scope_start_idx is distinct from old.scope_start_idx or new.scope_end_idx is distinct from old.scope_end_idx then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_core_fields_are_immutable'));
  end if;
  return new;
end
$$;

create or replace function private.create_exam(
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
  v_direct boolean;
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
  -- D93: المشرف ومن فوقه ينشئ مباشرة؛ ومعلم الحلقة ينشئ فيبقى الاختبار بانتظار اعتماد المشرف
  v_direct := private.has_permission('exams.create', v_center, private.exam_qualifier(p_kind));
  if not v_direct and not (private.actor_ok(v_actor) and p_circle is not null and private.teaches_circle_for(v_actor, p_circle)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;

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
                            scheduled_at, examiner_id, client_op_id, status)
  values (btrim(p_title), p_kind, t.id,
          jsonb_build_object('name', t.name, 'version', t.version, 'kind', t.kind, 'criteria', t.criteria, 'grade_bands', t.grade_bands),
          p_circle, v_center, v_course, p_scope_start, p_scope_end, p_scheduled_at, p_examiner, p_client_op_id,
          case when v_direct then 'draft' else 'pending_approval' end)
  returning * into e;
  insert into public.exam_candidates (exam_id, student_id) select e.id, s from unnest(v_students) s;
  return to_jsonb(e) || jsonb_build_object('candidates', cardinality(v_students));
end
$$;

create or replace function private.set_exam_status(p_exam uuid, p_status text, p_scheduled_at timestamptz, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.exams;
  v_ok boolean;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  -- D93: المعلم المختار للرصد يبدأ الرصد وينهيه
  if not (private.has_permission('exams.create', e.center_id, private.exam_qualifier(e.kind))
          or (e.examiner_id = (select auth.uid()) and (e.status, p_status) in (('scheduled', 'scoring'), ('scoring', 'scored'), ('reopened', 'scoring')))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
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
  if not (
       private.has_permission('exams.score', e.center_id, private.exam_qualifier(e.kind))
       or (private.actor_ok(v_actor) and e.examiner_id = v_actor)) then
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
  return to_jsonb(e);
end
$$;

-- اعتماد المشرف لاختبار أنشأه معلم أو رفضه، واختيار من يرصد
create function private.review_exam(p_exam uuid, p_approve boolean, p_examiner uuid, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.exams;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('exams.create', e.center_id, private.exam_qualifier(e.kind));
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'pending_approval' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_pending_approval'));
  end if;
  if p_examiner is not null and not (
       exists (select 1 from public.center_memberships m where m.user_id = p_examiner and m.center_id = e.center_id and m.active)
       or exists (select 1 from public.user_global_roles r where r.user_id = p_examiner)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'examiner_not_in_center'));
  end if;
  update public.exams set status = case when not coalesce(p_approve, false) then 'cancelled' else 'draft' end,
         examiner_id = coalesce(p_examiner, examiner_id)
   where id = e.id returning * into e;
  return to_jsonb(e);
end
$$;
revoke all on function private.review_exam(uuid, boolean, uuid, int) from public, anon;
grant execute on function private.review_exam(uuid, boolean, uuid, int) to authenticated;
create function public.review_exam(p_exam uuid, p_approve boolean, p_expected_version int, p_examiner uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.review_exam(p_exam, p_approve, p_examiner, p_expected_version) $$;
revoke all on function public.review_exam(uuid, boolean, int, uuid) from public, anon;
grant execute on function public.review_exam(uuid, boolean, int, uuid) to authenticated;
