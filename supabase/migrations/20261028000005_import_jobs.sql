-- 3G: البنية الدائمة للاستيراد (06 §8): import_jobs، تحقق ثم تنفيذ ذري، كشف ملف مكرر، كشف تكرار الصف، وإلغاء استيراد كامل.
-- يشمل: أعمال الطلاب، وحضور المعلمين (تصحيح تاريخي). الاستيراد يمر بصلاحيات الإدخال اليدوي نفسها وقواعده (create_work_core).
-- (استيراد الطلاب والمعلمين من المرحلة 2 يبقى كما هو: N27.)

create table public.import_jobs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('student_work', 'teacher_attendance')),
  center_id uuid not null references public.centers (id),
  file_sha256 text not null check (file_sha256 ~ '^[0-9a-f]{64}$'),
  row_count int not null check (row_count > 0),
  status text not null default 'applied' check (status in ('applied', 'voided')),
  created_at timestamptz not null default now(),
  created_by uuid,
  voided_at timestamptz,
  voided_by uuid,
  void_reason text check (char_length(void_reason) between 3 and 500),
  check ((status = 'voided') = (voided_at is not null))
);
-- الملف نفسه لا يُطبَّق مرتين على المركز والنوع نفسيهما ما لم يُلغَ الأول
create unique index import_jobs_file_once on public.import_jobs (center_id, kind, file_sha256) where status = 'applied';
create trigger trg_audit after insert or update or delete on public.import_jobs
  for each row execute function private.audit_row();

alter table public.student_work add constraint student_work_import_fk foreign key (import_job_id) references public.import_jobs (id);
alter table public.teacher_attendance add constraint teacher_attendance_import_fk foreign key (import_job_id) references public.import_jobs (id);
create index student_work_import_idx on public.student_work (import_job_id) where import_job_id is not null;

alter table public.import_jobs enable row level security;
alter table public.import_jobs force row level security;
create policy import_jobs_select on public.import_jobs for select to authenticated
  using (private.has_permission('work.record_past_day', center_id));
grant select on public.import_jobs to authenticated;

-- ---------------------------------------------------------------- استيراد أعمال الطلاب
-- p_rows: [{row, username, circle, work_date, kind, quarters, note}] (المقدار بالأرباع). المخرج: {job_id, applied, errors[], count}
create function private.import_student_work(p_center uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean, p_allow_duplicate_file boolean)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r jsonb;
  v_errors jsonb := '[]';
  v_seen text[] := '{}';
  v_key text;
  v_student uuid;
  v_circle uuid;
  v_quarters int;
  v_kind text;
  v_date date;
  v_job uuid;
  v_detail text;
  v_n int := 0;
begin
  perform private.require_perm('work.record_past_day', p_center);
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 1000));
  end if;
  if p_file_sha256 is null or p_file_sha256 !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file_sha256')));
  end if;
  if not coalesce(p_allow_duplicate_file, false) and exists (
       select 1 from public.import_jobs where center_id = p_center and kind = 'student_work' and file_sha256 = p_file_sha256 and status = 'applied') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'file_already_imported'));
  end if;

  -- المرور الأول: كل صف في نقطة حفظ تُلغى دائماً (تحقق فقط)، وتُجمع كل الأخطاء
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    begin
      select s.id into v_student from public.students s join public.profiles p on p.id = s.profile_id
      where p.username = lower(btrim(r ->> 'username')) and s.home_center_id = p_center;
      if v_student is null then perform private.raise_error('not_found', jsonb_build_object('reason', 'student_not_found')); end if;
      select c.id into v_circle from public.circles c where c.center_id = p_center and c.name = btrim(r ->> 'circle');
      if v_circle is null then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_found')); end if;
      v_date := (r ->> 'work_date')::date;
      v_quarters := (r ->> 'quarters')::int;
      v_kind := r ->> 'kind';
      v_key := concat_ws('|', v_student, v_circle, v_date, v_kind, v_quarters);
      if v_key = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      if exists (select 1 from public.student_work w where w.student_id = v_student and w.circle_id = v_circle and w.work_date = v_date
                 and w.kind = v_kind and w.quarters = v_quarters and w.voided_at is null) then
        perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_suspect'));
      end if;
      v_seen := v_seen || v_key;
      -- التحقق الكامل بقواعد الإدخال اليدوي، ثم إلغاء الأثر
      begin
        perform private.create_work_core(v_student, v_circle, v_date, v_kind, v_quarters, null, null, r ->> 'note', null, null, null, null);
        raise exception using errcode = 'P0002', message = 'dry_run_rollback';
      exception when sqlstate 'P0002' then
        null;
      end;
    exception
      when others then
        get stacked diagnostics v_detail = pg_exception_detail;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row', r -> 'row',
          'code', case when sqlstate = 'P0001' then sqlerrm else 'validation_failed' end,
          'reason', case when sqlstate = 'P0001' then (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end) else 'bad_value' end));
    end;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;

  -- المرور الثاني: التطبيق (ذري: أي فشل غير متوقع يُلغي الاستدعاء كله)
  insert into public.import_jobs (kind, center_id, file_sha256, row_count, created_by)
  values ('student_work', p_center, p_file_sha256, v_n, (select auth.uid())) returning id into v_job;
  for r in select * from jsonb_array_elements(p_rows) loop
    select s.id into v_student from public.students s join public.profiles p on p.id = s.profile_id
      where p.username = lower(btrim(r ->> 'username')) and s.home_center_id = p_center;
    select c.id into v_circle from public.circles c where c.center_id = p_center and c.name = btrim(r ->> 'circle');
    perform private.create_work_core(v_student, v_circle, (r ->> 'work_date')::date, r ->> 'kind', (r ->> 'quarters')::int,
                                     null, null, r ->> 'note', null, null, null, v_job);
  end loop;
  return jsonb_build_object('applied', true, 'job_id', v_job, 'errors', '[]'::jsonb, 'count', v_n);
end
$$;

-- ---------------------------------------------------------------- استيراد حضور المعلمين (تصحيح تاريخي)
-- p_rows: [{row, username, work_date, status}]
create function private.import_teacher_attendance(p_center uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean, p_allow_duplicate_file boolean)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r jsonb;
  v_errors jsonb := '[]';
  v_seen text[] := '{}';
  v_key text;
  v_user uuid;
  v_date date;
  v_status text;
  v_today date;
  v_job uuid;
  v_detail text;
  v_n int := 0;
begin
  perform private.require_perm('teacher_attendance.correct', p_center);
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 1000));
  end if;
  if p_file_sha256 is null or p_file_sha256 !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file_sha256')));
  end if;
  if not coalesce(p_allow_duplicate_file, false) and exists (
       select 1 from public.import_jobs where center_id = p_center and kind = 'teacher_attendance' and file_sha256 = p_file_sha256 and status = 'applied') then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'file_already_imported'));
  end if;
  v_today := private.center_today(p_center);

  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    begin
      select m.user_id into v_user from public.center_memberships m join public.profiles p on p.id = m.user_id
      where p.username = lower(btrim(r ->> 'username')) and m.center_id = p_center and m.role = 'teacher' limit 1;
      if v_user is null then perform private.raise_error('not_found', jsonb_build_object('reason', 'teacher_not_found')); end if;
      v_date := (r ->> 'work_date')::date;
      v_status := r ->> 'status';
      if v_status not in ('present', 'absent', 'excused') or v_date > v_today then
        perform private.raise_error('validation_failed', jsonb_build_object('reason', 'bad_status_or_date'));
      end if;
      v_key := concat_ws('|', v_user, v_date);
      if v_key = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      if exists (select 1 from public.teacher_attendance a where a.user_id = v_user and a.work_date = v_date) then
        perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_suspect'));
      end if;
      v_seen := v_seen || v_key;
    exception
      when others then
        get stacked diagnostics v_detail = pg_exception_detail;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row', r -> 'row',
          'code', case when sqlstate = 'P0001' then sqlerrm else 'validation_failed' end,
          'reason', case when sqlstate = 'P0001' then (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end) else 'bad_value' end));
    end;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;

  insert into public.import_jobs (kind, center_id, file_sha256, row_count, created_by)
  values ('teacher_attendance', p_center, p_file_sha256, v_n, (select auth.uid())) returning id into v_job;
  for r in select * from jsonb_array_elements(p_rows) loop
    select m.user_id into v_user from public.center_memberships m join public.profiles p on p.id = m.user_id
      where p.username = lower(btrim(r ->> 'username')) and m.center_id = p_center and m.role = 'teacher' limit 1;
    insert into public.teacher_attendance (user_id, center_id, work_date, status, source, correction_reason, corrected_by, import_job_id)
    values (v_user, p_center, (r ->> 'work_date')::date, r ->> 'status', 'correction', 'استيراد سجل سابق من ملف', (select auth.uid()), v_job);
  end loop;
  return jsonb_build_object('applied', true, 'job_id', v_job, 'errors', '[]'::jsonb, 'count', v_n);
end
$$;

-- ---------------------------------------------------------------- إلغاء استيراد كامل
create function private.void_import(p_job uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  j public.import_jobs;
  v_n int;
begin
  select * into j from public.import_jobs where id = p_job for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm(case j.kind when 'student_work' then 'work.record_past_day' else 'teacher_attendance.correct' end, j.center_id);
  if j.status <> 'applied' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'import_already_voided')); end if;
  if p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  if j.kind = 'student_work' then
    update public.student_work set voided_at = now(), voided_by = (select auth.uid()), void_reason = 'إلغاء استيراد: ' || btrim(p_reason)
    where import_job_id = j.id and voided_at is null;
    get diagnostics v_n = row_count;
  else
    delete from public.teacher_attendance where import_job_id = j.id;
    get diagnostics v_n = row_count;
  end if;
  update public.import_jobs set status = 'voided', voided_at = now(), voided_by = (select auth.uid()), void_reason = btrim(p_reason)
  where id = j.id returning * into j;
  return to_jsonb(j) || jsonb_build_object('affected_rows', v_n);
end
$$;

-- ---------------------------------------------------------------- الأغلفة والامتيازات
create function public.import_student_work(p_center uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean default true, p_allow_duplicate_file boolean default false)
returns jsonb language sql security invoker set search_path = '' as $$ select private.import_student_work(p_center, p_file_sha256, p_rows, p_dry_run, p_allow_duplicate_file) $$;
create function public.import_teacher_attendance(p_center uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean default true, p_allow_duplicate_file boolean default false)
returns jsonb language sql security invoker set search_path = '' as $$ select private.import_teacher_attendance(p_center, p_file_sha256, p_rows, p_dry_run, p_allow_duplicate_file) $$;
create function public.void_import(p_job uuid, p_reason text)
returns jsonb language sql security invoker set search_path = '' as $$ select private.void_import(p_job, p_reason) $$;

revoke all on function
  private.import_student_work(uuid, text, jsonb, boolean, boolean), private.import_teacher_attendance(uuid, text, jsonb, boolean, boolean),
  private.void_import(uuid, text),
  public.import_student_work(uuid, text, jsonb, boolean, boolean), public.import_teacher_attendance(uuid, text, jsonb, boolean, boolean),
  public.void_import(uuid, text)
  from public, anon, authenticated;
grant execute on function
  private.import_student_work(uuid, text, jsonb, boolean, boolean), private.import_teacher_attendance(uuid, text, jsonb, boolean, boolean),
  private.void_import(uuid, text),
  public.import_student_work(uuid, text, jsonb, boolean, boolean), public.import_teacher_attendance(uuid, text, jsonb, boolean, boolean),
  public.void_import(uuid, text)
  to authenticated;
