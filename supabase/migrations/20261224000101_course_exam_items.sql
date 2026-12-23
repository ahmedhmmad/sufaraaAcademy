-- spec/120 (D282): درجة اختبار الدورة: من 100 مباشرة، أو بنود يكتبها المعلم بدرجاتها العظمى ومجموعها 100، بسلّم تقدير موحّد وبلا خصم أخطاء.
alter table public.exams alter column template_id drop not null;
alter table public.exams add constraint exams_template_or_scheme check (template_id is not null or (kind like 'course%' and template_snapshot ? 'scheme'));

-- لقطة الاختبار: وزن البند = درجته العظمى، فالمجموع من 100 هو جمع الدرجات نفسها
create function private.course_exam_snapshot(p_kind text, p_items jsonb) returns jsonb
language plpgsql immutable set search_path = ''
as $$
declare
  it jsonb;
  v_items jsonb := '[]';
  v_labels text[] := '{}';
  v_label text;
  v_max numeric;
  v_sum numeric := 0;
  v_crit jsonb;
  v_bands jsonb := '[{"min":95,"label":"ممتاز مرتفع"},{"min":90,"label":"ممتاز"},{"min":85,"label":"جيد جداً مرتفع"},{"min":80,"label":"جيد جداً"},{"min":75,"label":"جيد مرتفع"},{"min":70,"label":"جيد"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]';
begin
  if p_items is null or jsonb_typeof(p_items) = 'null' then
    v_items := '[{"key":"total","label":"الدرجة","weight":100,"max":100}]';
  else
    if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 10 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'reason', 'exam_items_invalid'));
    end if;
    for it in select * from jsonb_array_elements(p_items) loop
      v_label := regexp_replace(btrim(coalesce(it ->> 'label', '')), '\s+', ' ', 'g');
      if jsonb_typeof(it) <> 'object' or char_length(v_label) not between 1 and 60 or v_label = any (v_labels)
         or jsonb_typeof(it -> 'max') is distinct from 'number' then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'reason', 'exam_items_invalid'));
      end if;
      v_max := (it ->> 'max')::numeric;
      if v_max <= 0 or v_max > 100 or v_max <> round(v_max, 2) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'reason', 'exam_items_invalid'));
      end if;
      v_labels := v_labels || v_label;
      v_sum := v_sum + v_max;
      v_items := v_items || jsonb_build_array(jsonb_build_object('key', 'i' || cardinality(v_labels), 'label', v_label, 'weight', v_max, 'max', v_max));
    end loop;
    if v_sum <> 100 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'reason', 'exam_items_sum'));
    end if;
  end if;
  v_crit := jsonb_build_object('items', v_items, 'pass_mark', 60);
  perform private.validate_evaluation_template(v_crit, v_bands);
  return jsonb_build_object('name', case when jsonb_array_length(v_items) = 1 then 'درجة واحدة من 100' else 'مقسّمة على بنود' end,
                            'version', 1, 'kind', p_kind, 'criteria', v_crit, 'grade_bands', v_bands,
                            'scheme', case when jsonb_array_length(v_items) = 1 then 'full' else 'items' end);
end
$$;

create or replace function private.exams_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.kind <> old.kind
     -- D282: بنود اختبار الدورة تُعدَّل قبل بدء الرصد
     or ((new.template_id is distinct from old.template_id or new.template_snapshot <> old.template_snapshot)
         and not (old.kind like 'course%' and old.status in ('pending_approval', 'draft', 'scheduled') and new.template_snapshot ? 'scheme'))
     or new.center_id <> old.center_id or new.circle_id is distinct from old.circle_id
     or (new.examiner_id <> old.examiner_id and old.status <> 'pending_approval'
         and not (old.kind like 'course%' and old.status in ('draft', 'scheduled')))
     or new.scope_start_idx is distinct from old.scope_start_idx or new.scope_end_idx is distinct from old.scope_end_idx
     or new.program is distinct from old.program or new.exam_date is distinct from old.exam_date then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_core_fields_are_immutable'));
  end if;
  return new;
end
$$;

drop function public.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid);
drop function private.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid);
create or replace function private.create_course_exam(p_circle uuid, p_title text, p_kind text, p_template_id uuid, p_committee uuid[], p_external text[],
                                           p_scheduled_at timestamptz, p_client_op_id uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  t public.evaluation_templates;
  e public.exams;
  v_direct boolean;
  v_com jsonb;
  v_students uuid[];
  v_u uuid;
  v_snap jsonb;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if p_kind is null or p_kind not in ('course_final', 'course_test') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  if c.type <> 'course' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_kind_circle_type_mismatch'));
  end if;
  -- D93: المشرف ومن فوقه ينشئ مباشرة، ومعلم الدورة ينشئ بانتظار اعتماد المشرف
  v_direct := private.has_permission('exams.create', c.center_id, 'course');
  if not v_direct and not (private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, p_circle)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  if p_client_op_id is not null then
    select * into e from public.exams where created_by = v_actor and client_op_id = p_client_op_id;
    if found then return to_jsonb(e); end if;
  end if;
  -- D282: الأصل درجة من 100 أو بنود مجموعها 100 بالسلّم الموحّد؛ والقالب باقٍ لمن يمرّره
  if p_template_id is null then
    v_snap := private.course_exam_snapshot(p_kind, p_items);
  else
    select * into t from public.evaluation_templates where id = p_template_id;
    if not found then perform private.raise_error('not_found'); end if;
    if not t.active then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_inactive')); end if;
    if t.kind not like 'course%' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'template_kind_mismatch')); end if;
    v_snap := jsonb_build_object('name', t.name, 'version', t.version, 'kind', t.kind, 'criteria', t.criteria, 'grade_bands', t.grade_bands);
  end if;
  if p_title is null or char_length(btrim(p_title)) not between 2 and 160 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title')));
  end if;
  v_com := private.check_course_committee(p_circle, p_committee, p_external);
  select coalesce(array_agg(en.student_id), '{}') into v_students from public.enrollments en where en.circle_id = p_circle and en.status = 'active';

  insert into public.exams (title, kind, template_id, template_snapshot, circle_id, center_id, course_id, scheduled_at, examiner_id, client_op_id, status, external_examiners)
  values (btrim(p_title), p_kind, p_template_id,
          v_snap,
          p_circle, c.center_id, (select id from public.courses where circle_id = p_circle), p_scheduled_at, (v_com ->> 'examiner')::uuid, p_client_op_id,
          case when v_direct then 'draft' else 'pending_approval' end,
          array(select jsonb_array_elements_text(v_com -> 'external')))
  returning * into e;
  insert into public.exam_candidates (exam_id, student_id) select e.id, s from unnest(v_students) s;
  insert into public.exam_committee (exam_id, user_id) select e.id, u::uuid from jsonb_array_elements_text(v_com -> 'members') u;
  -- المختبِر يُشعَر من exam_notify، وبقية الأعضاء هنا؛ ومن ينتظر اعتماد إنشائه يُشعَر أعضاؤه بعده
  if v_direct then
    for v_u in select m.user_id from public.exam_committee m where m.exam_id = e.id and m.user_id not in (v_actor, e.examiner_id) loop
      perform private.notify(v_u, 'exam_assigned', 'أُضفت إلى لجنة اختبار', e.title, '/exams/' || e.id, 'exam', e.id);
    end loop;
  end if;
  return to_jsonb(e) || jsonb_build_object('candidates', cardinality(v_students));
end
$$;

-- تعديل البنود قبل بدء الرصد: من يعدّل اللجنة نفسه (spec/119)
create function private.set_course_exam_items(p_exam uuid, p_items jsonb, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  e public.exams;
begin
  select * into e from public.exams where id = p_exam for update;
  if not found or e.kind not like 'course%' or e.circle_id is null then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('exams.create', e.center_id, 'course')
          or (e.status = 'pending_approval' and e.created_by = v_actor and private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, e.circle_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  perform private.check_version(p_expected_version, e.version);
  if e.status not in ('pending_approval', 'draft', 'scheduled') or exists (select 1 from public.exam_results r where r.exam_id = e.id) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_items_locked'));
  end if;
  update public.exams set template_id = null, template_snapshot = private.course_exam_snapshot(e.kind, p_items) where id = e.id returning * into e;
  return to_jsonb(e);
end
$$;

-- التقدير بالسلّم الموحّد يُكتب في كشف الدورة أيضاً، كما في الكشوف الورقية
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
    values (e.course_id, x.student_id, x.total, v_date, e.id, x.passed, case when v_paper or e.template_snapshot ? 'scheme' then x.grade end)
    on conflict (course_id, student_id) do update
      set theory_mark = coalesce(excluded.theory_mark, course_results.theory_mark), exam_date = excluded.exam_date,
          source_exam_id = excluded.source_exam_id, exam_passed = excluded.exam_passed,
          committee_grade = coalesce(excluded.committee_grade, course_results.committee_grade);
    perform private.apply_course_exam(e.course_id, x.student_id, true);
  end loop;
end
$$;

create function public.create_course_exam(p_circle uuid, p_title text, p_kind text, p_template_id uuid, p_committee uuid[], p_external text[] default '{}',
                                          p_scheduled_at timestamptz default null, p_client_op_id uuid default null, p_items jsonb default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.create_course_exam(p_circle, p_title, p_kind, p_template_id, p_committee, p_external, p_scheduled_at, p_client_op_id, p_items) $$;
create function public.set_course_exam_items(p_exam uuid, p_expected_version int, p_items jsonb default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_course_exam_items(p_exam, p_items, p_expected_version) $$;

revoke all on function private.course_exam_snapshot(text, jsonb) from public, anon, authenticated;
revoke all on function private.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid, jsonb), private.set_course_exam_items(uuid, jsonb, int),
  public.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid, jsonb), public.set_course_exam_items(uuid, int, jsonb) from public, anon;
grant execute on function private.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid, jsonb), private.set_course_exam_items(uuid, jsonb, int),
  public.create_course_exam(uuid, text, text, uuid, uuid[], text[], timestamptz, uuid, jsonb), public.set_course_exam_items(uuid, int, jsonb) to authenticated;
notify pgrst, 'reload schema';
