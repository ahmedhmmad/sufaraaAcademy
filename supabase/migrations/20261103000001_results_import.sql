-- المرحلة 4E (spec/29، D96): استيراد نتائج اختبار ودرجات دورة من Excel.
-- كل صف يمر على دالة الرصد اليدوي نفسها (submit_exam_scores / submit_course_grades)، فلا قاعدة ولا صلاحية جديدة.
-- إلغاء الاستيراد يعيد الدرجات إلى ما كانت عليه قبله (لقطة prior)، ولا يُسمح به بعد الاعتماد.

alter table public.import_jobs drop constraint import_jobs_kind_check;
alter table public.import_jobs add constraint import_jobs_kind_check
  check (kind in ('student_work', 'teacher_attendance', 'exam_results', 'course_grades'));
alter table public.import_jobs
  add column target_id uuid,
  add column prior jsonb;
alter table public.import_jobs add constraint import_jobs_target_check
  check ((kind in ('exam_results', 'course_grades')) = (target_id is not null));
create index import_jobs_target_idx on public.import_jobs (target_id) where target_id is not null;
-- الملف نفسه مرة واحدة لكل اختبار أو دورة (بدل المركز)
drop index public.import_jobs_file_once;
create unique index import_jobs_file_once on public.import_jobs (center_id, kind, coalesce(target_id, '00000000-0000-0000-0000-000000000000'::uuid), file_sha256)
  where status = 'applied';

drop policy import_jobs_select on public.import_jobs;
create policy import_jobs_select on public.import_jobs for select to authenticated
  using (
    (kind in ('student_work', 'teacher_attendance') and private.has_permission('work.record_past_day', center_id))
    or (kind = 'exam_results' and (created_by = (select auth.uid()) or private.has_permission('exams.score', center_id)))
    or (kind = 'course_grades' and (created_by = (select auth.uid()) or private.can_grade_course(target_id)))
  );

-- يجمع خطأ صف واحد بصيغة الاستيراد المعتادة
create function private.import_row_error(p_row jsonb, p_state text, p_msg text, p_detail text) returns jsonb
language sql immutable set search_path = ''
as $$
  select jsonb_build_object('row', p_row,
    'code', case when p_state = 'P0001' then p_msg else 'validation_failed' end,
    'reason', case when p_state = 'P0001' then (case when p_detail like '{%' then p_detail::jsonb ->> 'reason' end) else 'bad_value' end)
$$;

-- ---------------------------------------------------------------- نتائج اختبار
-- p_rows: [{row, student_id, scores:{key:n}, mistakes, hesitations}]
create function private.import_exam_results(p_exam uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean, p_allow_duplicate_file boolean)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.exams;
  r jsonb;
  v_item jsonb;
  v_items jsonb := '[]';
  v_errors jsonb := '[]';
  v_seen uuid[] := '{}';
  v_student uuid;
  v_prior jsonb;
  v_job uuid;
  v_state text; v_msg text; v_detail text;
  v_n int := 0;
begin
  select * into e from public.exams where id = p_exam;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('exams.score', e.center_id, private.exam_qualifier(e.kind))
          or (private.actor_ok((select auth.uid())) and e.examiner_id = (select auth.uid()))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.score'));
  end if;
  if e.status <> 'scoring' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_scoring')); end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 500));
  end if;
  if p_file_sha256 is null or p_file_sha256 !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file_sha256')));
  end if;
  if not coalesce(p_allow_duplicate_file, false) and exists (
       select 1 from public.import_jobs where kind = 'exam_results' and target_id = e.id and file_sha256 = p_file_sha256 and status = 'applied') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'file_already_imported'));
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    begin
      v_student := (r ->> 'student_id')::uuid;
      if v_student = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      v_seen := v_seen || v_student;
      -- الملاحظة المرصودة سابقاً تبقى كما هي
      v_item := jsonb_build_object('student_id', v_student, 'scores', r -> 'scores', 'mistakes', r -> 'mistakes', 'hesitations', r -> 'hesitations',
                                   'notes', (select x.notes from public.exam_results x where x.exam_id = e.id and x.student_id = v_student));
      -- التحقق بدالة الرصد اليدوي نفسها، ثم إلغاء الأثر
      begin
        perform private.submit_exam_scores(e.id, jsonb_build_array(v_item));
        raise exception using errcode = 'P0002', message = 'dry_run_rollback';
      exception when sqlstate 'P0002' then null;
      end;
      v_items := v_items || jsonb_build_array(v_item);
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text, v_detail = pg_exception_detail;
      v_errors := v_errors || jsonb_build_array(private.import_row_error(r -> 'row', v_state, v_msg, v_detail));
    end;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('student_id', s.sid, 'row',
           (select to_jsonb(x) from public.exam_results x where x.exam_id = e.id and x.student_id = s.sid))), '[]')
    into v_prior from unnest(v_seen) s(sid);
  insert into public.import_jobs (kind, center_id, target_id, file_sha256, row_count, created_by, prior)
  values ('exam_results', e.center_id, e.id, p_file_sha256, v_n, (select auth.uid()), v_prior) returning id into v_job;
  perform private.submit_exam_scores(e.id, v_items);
  return jsonb_build_object('applied', true, 'job_id', v_job, 'errors', '[]'::jsonb, 'count', v_n);
end
$$;

-- ---------------------------------------------------------------- درجات دورة
-- p_rows: [{row, student_id, grades:{assessment_id: n|null}}]. الخلية الفارغة لا تمسح إلا مع p_clear_blanks (D96-2)
create function private.import_course_grades(p_course uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean, p_allow_duplicate_file boolean, p_clear_blanks boolean)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r jsonb;
  g record;
  v_row_items jsonb;
  v_items jsonb := '[]';
  v_errors jsonb := '[]';
  v_seen uuid[] := '{}';
  v_student uuid;
  v_prior jsonb;
  v_job uuid;
  v_state text; v_msg text; v_detail text;
  v_n int := 0;
begin
  if not private.can_grade_course(p_course) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.write')); end if;
  if not exists (select 1 from public.courses where id = p_course and results_status = 'open') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_results_locked'));
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 500));
  end if;
  if p_file_sha256 is null or p_file_sha256 !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file_sha256')));
  end if;
  if not coalesce(p_allow_duplicate_file, false) and exists (
       select 1 from public.import_jobs where kind = 'course_grades' and target_id = p_course and file_sha256 = p_file_sha256 and status = 'applied') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'file_already_imported'));
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    begin
      v_student := (r ->> 'student_id')::uuid;
      if v_student = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      v_seen := v_seen || v_student;
      if jsonb_typeof(r -> 'grades') <> 'object' then
        perform private.raise_error('validation_failed', jsonb_build_object('reason', 'bad_value'));
      end if;
      v_row_items := '[]';
      for g in select key, value from jsonb_each(r -> 'grades') loop
        if jsonb_typeof(g.value) = 'null' and not coalesce(p_clear_blanks, false) then continue; end if;
        v_row_items := v_row_items || jsonb_build_array(jsonb_build_object('student_id', v_student, 'assessment_id', g.key, 'score', g.value));
      end loop;
      if jsonb_array_length(v_row_items) > 0 then
        begin
          perform private.submit_course_grades(p_course, v_row_items);
          raise exception using errcode = 'P0002', message = 'dry_run_rollback';
        exception when sqlstate 'P0002' then null;
        end;
      end if;
      v_items := v_items || v_row_items;
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text, v_detail = pg_exception_detail;
      v_errors := v_errors || jsonb_build_array(private.import_row_error(r -> 'row', v_state, v_msg, v_detail));
    end;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;
  if jsonb_array_length(v_items) = 0 then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'nothing_to_import'));
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('student_id', s.sid, 'assessment_id', a.id,
           'score', (select x.score from public.course_grades x where x.assessment_id = a.id and x.student_id = s.sid))), '[]')
    into v_prior from unnest(v_seen) s(sid) cross join public.course_assessments a where a.course_id = p_course;
  insert into public.import_jobs (kind, center_id, target_id, file_sha256, row_count, created_by, prior)
  values ('course_grades', private.course_center(p_course), p_course, p_file_sha256, v_n, (select auth.uid()), v_prior) returning id into v_job;
  perform private.submit_course_grades(p_course, v_items);
  return jsonb_build_object('applied', true, 'job_id', v_job, 'errors', '[]'::jsonb, 'count', v_n);
end
$$;

-- ---------------------------------------------------------------- إلغاء الاستيراد: يشمل النوعين الجديدين (D96-1: إعادة ما كان قبله)
create or replace function private.void_import(p_job uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  j public.import_jobs;
  e public.exams;
  p jsonb;
  v_n int := 0;
begin
  select * into j from public.import_jobs where id = p_job for update;
  if not found then perform private.raise_error('not_found'); end if;
  if j.status <> 'applied' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'import_already_voided')); end if;
  if p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;

  if j.kind = 'student_work' then
    perform private.require_perm('work.record_past_day', j.center_id);
    update public.student_work set voided_at = now(), voided_by = (select auth.uid()), void_reason = 'إلغاء استيراد: ' || btrim(p_reason)
    where import_job_id = j.id and voided_at is null;
    get diagnostics v_n = row_count;
  elsif j.kind = 'teacher_attendance' then
    perform private.require_perm('teacher_attendance.correct', j.center_id);
    delete from public.teacher_attendance where import_job_id = j.id;
    get diagnostics v_n = row_count;
  elsif j.kind = 'exam_results' then
    select * into e from public.exams where id = j.target_id for update;
    if not (private.has_permission('exams.score', e.center_id, private.exam_qualifier(e.kind))
            or (private.actor_ok((select auth.uid())) and e.examiner_id = (select auth.uid()))) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.score'));
    end if;
    if e.status <> 'scoring' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'exam_not_scoring')); end if;
    for p in select * from jsonb_array_elements(j.prior) loop
      if jsonb_typeof(p -> 'row') = 'object' then
        update public.exam_results x set scores = p -> 'row' -> 'scores', mistakes = (p -> 'row' ->> 'mistakes')::int,
               hesitations = (p -> 'row' ->> 'hesitations')::int, total = (p -> 'row' ->> 'total')::numeric,
               grade = p -> 'row' ->> 'grade', passed = (p -> 'row' ->> 'passed')::boolean, notes = p -> 'row' ->> 'notes',
               entered_by = (select auth.uid())
         where x.exam_id = e.id and x.student_id = (p ->> 'student_id')::uuid;
      else
        delete from public.exam_results x where x.exam_id = e.id and x.student_id = (p ->> 'student_id')::uuid;
      end if;
      v_n := v_n + 1;
    end loop;
  else
    if not private.can_grade_course(j.target_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'course_grades.write')); end if;
    perform 1 from public.courses where id = j.target_id and results_status = 'open' for update;
    if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_results_locked')); end if;
    for p in select * from jsonb_array_elements(j.prior) loop
      if jsonb_typeof(p -> 'score') = 'number' then
        insert into public.course_grades (assessment_id, student_id, score, graded_by)
        values ((p ->> 'assessment_id')::uuid, (p ->> 'student_id')::uuid, (p ->> 'score')::numeric, (select auth.uid()))
        on conflict (assessment_id, student_id) do update set score = excluded.score, graded_by = excluded.graded_by, graded_at = now();
      else
        delete from public.course_grades where assessment_id = (p ->> 'assessment_id')::uuid and student_id = (p ->> 'student_id')::uuid;
      end if;
      v_n := v_n + 1;
    end loop;
    perform private.recompute_course_results(j.target_id);
  end if;

  update public.import_jobs set status = 'voided', voided_at = now(), voided_by = (select auth.uid()), void_reason = btrim(p_reason)
  where id = j.id returning * into j;
  return to_jsonb(j) - 'prior' || jsonb_build_object('affected_rows', v_n);
end
$$;

-- ---------------------------------------------------------------- الأغلفة والامتيازات
create function public.import_exam_results(p_exam uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean default true, p_allow_duplicate_file boolean default false)
returns jsonb language sql security invoker set search_path = '' as $$ select private.import_exam_results(p_exam, p_file_sha256, p_rows, p_dry_run, p_allow_duplicate_file) $$;
create function public.import_course_grades(p_course uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean default true, p_allow_duplicate_file boolean default false, p_clear_blanks boolean default false)
returns jsonb language sql security invoker set search_path = '' as $$ select private.import_course_grades(p_course, p_file_sha256, p_rows, p_dry_run, p_allow_duplicate_file, p_clear_blanks) $$;

revoke all on function
  private.import_row_error(jsonb, text, text, text),
  private.import_exam_results(uuid, text, jsonb, boolean, boolean), private.import_course_grades(uuid, text, jsonb, boolean, boolean, boolean),
  public.import_exam_results(uuid, text, jsonb, boolean, boolean), public.import_course_grades(uuid, text, jsonb, boolean, boolean, boolean)
  from public, anon, authenticated;
grant execute on function
  private.import_row_error(jsonb, text, text, text),
  private.import_exam_results(uuid, text, jsonb, boolean, boolean), private.import_course_grades(uuid, text, jsonb, boolean, boolean, boolean),
  public.import_exam_results(uuid, text, jsonb, boolean, boolean), public.import_course_grades(uuid, text, jsonb, boolean, boolean, boolean)
  to authenticated;
