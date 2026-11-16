-- D104 (1/3): المقدار حرّ (كسور بلا قيد الربع). أعمدة المقدار تصير numeric(9,3) بوحدتها القائمة (ربع صفحة = 0.25 صفحة)،
-- فيبقى كل ما بُني عليها صحيحاً دون فقد، وتُقبل قيم مثل 1.2 (= 0.3 صفحة). الربع أزرار مساعدة في الإدخال فقط.
-- ملف مولَّد من تعريفات الدوال القائمة (تعديل الأنواع int → numeric وحدّ الأدنى > 0).

alter table public.student_work alter column quarters type numeric(9,3);
alter table public.student_progress
  alter column total_new_quarters type numeric(9,3), alter column total_review_quarters type numeric(9,3),
  alter column quarters_in_current_juz type numeric(9,3), alter column juz_limit_quarters type numeric(9,3);
alter table public.student_juz_completions alter column at_total_quarters type numeric(9,3), alter column carry_quarters type numeric(9,3);
alter table public.monthly_report_rows alter column new_quarters type numeric(9,3), alter column review_quarters type numeric(9,3);
alter table public.student_details alter column plan_quarters type numeric(9,3);

drop function private.create_work_core(uuid, uuid, date, text, integer, integer, integer, text, uuid, uuid, uuid, uuid);
drop function private.create_work(uuid, uuid, date, text, integer, integer, integer, text, uuid, uuid, uuid);
drop function private.update_work(uuid, integer, integer, integer, boolean, text, integer);
drop function private.confirm_juz_completion(uuid, integer);
drop function public.create_work(uuid, uuid, text, integer, date, integer, integer, text, uuid, uuid, uuid);
drop function public.update_work(uuid, integer, integer, integer, integer, boolean, text);
drop function public.confirm_juz_completion(uuid, integer);
drop function private.set_student_details(uuid, text, date, text, text, text, text, integer, text, integer, date, text[]);
drop function public.set_student_details(uuid, text, date, text, text, text, text, integer, text, integer, date, text[]);

CREATE OR REPLACE FUNCTION private.recompute_student_progress(p_student uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.students;
  v_limit numeric;
  v_base_limit numeric;
  v_last_limit numeric;
  v_start smallint;
  v_dir text;
  v_total_new numeric;
  v_total_rev numeric;
  v_last date;
  v_k int;
  v_last_at numeric;
  v_last_carry numeric;
  v_in_juz numeric;
  v_cur smallint;
  v_by uuid;
  v_done int;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  v_base_limit := coalesce((select (settings ->> 'juz_quarters')::int from public.centers where id = s.home_center_id), 80);
  if v_base_limit is null or v_base_limit < 1 then v_base_limit := 80; end if;
  v_last_limit := coalesce((select (settings ->> 'last_juz_quarters')::int from public.centers where id = s.home_center_id), 96);
  if v_last_limit is null or v_last_limit < 1 then v_last_limit := 96; end if;
  select coalesce(start_juz, 1), coalesce(direction, 'asc') into v_start, v_dir from public.student_progress where student_id = p_student;
  v_start := coalesce(v_start, 1);
  v_dir := coalesce(v_dir, 'asc');

  select coalesce(sum(quarters) filter (where kind = 'new_memorization'), 0),
         coalesce(sum(quarters) filter (where kind = 'review'), 0),
         max(work_date) filter (where kind in ('new_memorization', 'review'))
    into v_total_new, v_total_rev, v_last
  from public.student_work where student_id = p_student and voided_at is null;

  loop
    select count(*) into v_k from public.student_juz_completions where student_id = p_student;
    if v_k > 0 then
      -- آخر إتمام في تسلسل الطالب (بالموضع لا برقم الجزء: التنازلي ينقص، والتسلسل يدور)
      select c.at_total_quarters, c.carry_quarters into v_last_at, v_last_carry
      from public.student_juz_completions c where c.student_id = p_student
      order by private.juz_position(v_start, v_dir, c.juz) desc limit 1;
      v_in_juz := v_last_carry + greatest(v_total_new - v_last_at, 0);
    else
      v_in_juz := v_total_new;
    end if;
    v_cur := private.juz_at(v_start, v_dir, least(v_k, 29));
    v_limit := case when v_cur = 30 then v_last_limit else v_base_limit end;
    -- آخر أجزاء التسلسل (الختم) يؤكده المعلم يدوياً؛ وبعد الثلاثين لا شيء
    exit when v_k >= 29 or v_in_juz < v_limit;
    v_by := coalesce((select auth.uid()),
                     (select w.entered_by from public.student_work w where w.student_id = p_student order by w.created_at desc limit 1),
                     s.profile_id);
    insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by)
    values (p_student, s.home_center_id, v_cur, v_total_new, v_in_juz - v_limit, v_by);
  end loop;

  update public.student_juz_completions set inconsistent = (at_total_quarters > v_total_new) where student_id = p_student;
  select count(distinct juz) into v_done from public.student_juz_completions where student_id = p_student;

  insert into public.student_progress as sp (student_id, center_id, start_juz, direction, total_new_quarters, total_review_quarters, current_juz,
                                             quarters_in_current_juz, juz_limit_quarters, juz_completion_pending, last_work_date, recomputed_at,
                                             juz_completed_count, completed_quran)
  values (p_student, s.home_center_id, v_start, v_dir, v_total_new, v_total_rev, v_cur, v_in_juz, v_limit,
          v_k < 30 and v_in_juz >= v_limit, v_last, now(), v_done, private.student_completed_quran(p_student))
  on conflict (student_id) do update set
    center_id = excluded.center_id, total_new_quarters = excluded.total_new_quarters,
    total_review_quarters = excluded.total_review_quarters, current_juz = excluded.current_juz,
    quarters_in_current_juz = excluded.quarters_in_current_juz, juz_limit_quarters = excluded.juz_limit_quarters,
    juz_completion_pending = excluded.juz_completion_pending, last_work_date = excluded.last_work_date, recomputed_at = excluded.recomputed_at,
    juz_completed_count = excluded.juz_completed_count, completed_quran = excluded.completed_quran;
end
$function$;

CREATE OR REPLACE FUNCTION private.create_work_core(p_student uuid, p_circle uuid, p_work_date date, p_kind text, p_quarters numeric, p_start_idx integer, p_end_idx integer, p_note text, p_fulfills uuid, p_teacher uuid, p_client_op_id uuid, p_import_job uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  s public.students;
  w public.student_work;
  v_today date;
  v_date date;
  v_teacher uuid;
  v_max numeric;
  f public.student_work;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  -- الدورات لا تُتابَع بالحفظ والمراجعة (قد تكون تلاوة وأحكاماً وغيرها): الحضور والملاحظة فقط (D62)
  if c.type = 'course' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_has_no_work_log'));
  end if;

  -- إعادة الإرسال بنفس المعرّف ترجع السجل الأصلي
  if p_client_op_id is not null then
    select * into w from public.student_work where created_by = v_actor and client_op_id = p_client_op_id;
    if found then return private.work_with_progress(w); end if;
  end if;

  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if p_kind not in ('new_memorization', 'review', 'new_assignment') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  v_max := coalesce((select (settings ->> 'max_quarters')::int from public.centers where id = c.center_id), 80);
  if p_quarters is null or p_quarters <= 0 or p_quarters > v_max then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters'), 'max', v_max));
  end if;
  if (p_start_idx is null) <> (p_end_idx is null) or (p_start_idx is not null and (p_start_idx not between 1 and 6236 or p_end_idx not between p_start_idx and 6236)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx')));
  end if;

  -- التاريخ: اليوم بتوقيت المركز، أو يوم سابق بصلاحية «تسجيل الأعمال للأيام السابقة»، ولا مستقبل
  v_today := private.center_today(c.center_id);
  v_date := coalesce(p_work_date, v_today);
  if v_date > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date')));
  end if;
  -- يوم سابق: بصلاحية التسجيل للأيام السابقة، أو لمعلم الحلقة الذي أقرّ بحضوره في ذلك اليوم ضمن نافذة المركز (D54)
  if v_date < v_today
     and not (private.teaches_circle_for(v_actor, p_circle)
              and v_today - v_date <= private.teacher_backdate_days(c.center_id)
              and exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused'))) then
    perform private.require_perm('work.record_past_day', c.center_id);
  end if;

  -- الطالب مسجَّل في الحلقة في ذلك اليوم
  if not exists (select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle
                 and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_not_enrolled_on_date'));
  end if;
  -- الطالب الغائب أو المعذور لا يُرصد له حفظ ولا مراجعة ولا واجب (D55)؛ يُسجَّل غيابه فقط
  if p_import_job is null and exists (select 1 from public.student_attendance sa where sa.student_id = p_student and sa.circle_id = p_circle
                                      and sa.work_date = v_date and sa.status in ('absent', 'excused')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_absent_or_excused'));
  end if;
  -- اليوم مجدول للحلقة وانعقدت
  if not exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = p_circle and sl.weekday = extract(isodow from v_date)::smallint
                 and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_scheduled'));
  end if;
  if exists (select 1 from public.circle_cancellations x where x.circle_id = p_circle and x.work_date = v_date) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_cancelled'));
  end if;
  -- يوم مغلق إدارياً
  if private.is_day_closed(c.center_id, p_circle, v_date) then
    perform private.require_perm('work.correct_closed_day', c.center_id);
  end if;

  -- المعلم صاحب العمل: المعطى (يجب أن يدرّس الحلقة)، أو الفاعل إن كان يدرّسها
  v_teacher := coalesce(p_teacher, case when private.teaches_circle_for(v_actor, p_circle) then v_actor end);
  if v_teacher is not null and not exists (
       select 1 from public.circle_teachers ct where ct.circle_id = p_circle and ct.user_id = v_teacher
         and ct.valid_from <= v_date and (ct.valid_to is null or ct.valid_to >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_not_assigned_to_circle'));
  end if;
  -- سجل واحد لكل نوع (حفظ جديد/مراجعة) للطالب في الحلقة واليوم: التكرار يفسد الكشوف الشهرية والتقدم، فيُعدَّل السجل أو يُلغى (D69)
  if p_import_job is null and p_kind in ('new_memorization', 'review') and exists (
       select 1 from public.student_work sw
       where sw.student_id = p_student and sw.circle_id = p_circle and sw.work_date = v_date and sw.kind = p_kind and sw.voided_at is null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_already_recorded_today'));
  end if;
  -- لا نموذج أعمال قبل إقرار المعلم بحضوره (إلا لمن يسجّل الأيام السابقة بصلاحيته)
  if v_teacher is null then
    perform private.require_circle_perm('recitation.edit_any', p_circle);
  elsif not private.has_permission('work.record_past_day', c.center_id)
        and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher and ta.work_date = v_date and ta.status in ('present', 'excused')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_attendance_required'));
  end if;

  -- ربط الإنجاز بواجب
  if p_fulfills is not null then
    select * into f from public.student_work where id = p_fulfills;
    if p_kind <> 'new_memorization' or not found or f.student_id <> p_student or f.kind <> 'new_assignment' or f.voided_at is not null then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'invalid_assignment_reference'));
    end if;
  end if;

  begin
    insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters,
                                     start_idx, end_idx, note, fulfills_id, client_op_id, import_job_id)
    values (p_student, p_circle, c.center_id, v_teacher, v_actor, v_date, p_kind, p_quarters, p_start_idx, p_end_idx,
            nullif(btrim(p_note), ''), p_fulfills, p_client_op_id, p_import_job)
    returning * into w;
  exception
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters', 'start_idx', 'end_idx', 'note')));
    when unique_violation then
      -- طلبان متزامنان: إعادة الإرسال بالمعرّف نفسه ترجع السجل الذي سبق؛ وإلا فهو سجل ثانٍ من النوع نفسه في اليوم (D69)
      if p_client_op_id is not null then
        select * into w from public.student_work where created_by = v_actor and client_op_id = p_client_op_id;
        if found then return private.work_with_progress(w); end if;
      end if;
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_already_recorded_today'));
  end;
  return private.work_with_progress(w);
end
$function$;

CREATE OR REPLACE FUNCTION private.create_work(p_student uuid, p_circle uuid, p_work_date date, p_kind text, p_quarters numeric, p_start_idx integer, p_end_idx integer, p_note text, p_fulfills uuid, p_teacher uuid, p_client_op_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select private.create_work_core(p_student, p_circle, p_work_date, p_kind, p_quarters, p_start_idx, p_end_idx, p_note, p_fulfills, p_teacher, p_client_op_id, null) $function$;

CREATE OR REPLACE FUNCTION private.update_work(p_work uuid, p_quarters numeric, p_start_idx integer, p_end_idx integer, p_clear_position boolean, p_note text, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  w public.student_work;
  v_max numeric;
  v_start int;
  v_end int;
begin
  select * into w from public.student_work where id = p_work for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.authorize_work_change(w, 'recitation.edit_own');
  perform private.check_version(p_expected_version, w.version);
  if w.voided_at is not null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_is_voided'));
  end if;
  v_max := coalesce((select (settings ->> 'max_quarters')::int from public.centers where id = w.center_id), 80);
  if p_quarters is not null and (p_quarters <= 0 or p_quarters > v_max) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters'), 'max', v_max));
  end if;
  if coalesce(p_clear_position, false) then
    v_start := null; v_end := null;
  elsif p_start_idx is not null or p_end_idx is not null then
    if p_start_idx is null or p_end_idx is null or p_start_idx not between 1 and 6236 or p_end_idx not between p_start_idx and 6236 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx')));
    end if;
    v_start := p_start_idx; v_end := p_end_idx;
  else
    v_start := w.start_idx; v_end := w.end_idx;
  end if;
  update public.student_work set
    quarters = coalesce(p_quarters, quarters), start_idx = v_start, end_idx = v_end,
    note = case when p_note is null then note else nullif(btrim(p_note), '') end
  where id = w.id returning * into w;
  return private.work_with_progress(w);
end
$function$;

CREATE OR REPLACE FUNCTION private.confirm_juz_completion(p_student uuid, p_carry_quarters numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  sp public.student_progress;
  v_excess numeric;
begin
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('juz.confirm_completion', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'juz.confirm_completion'));
  end if;
  perform private.recompute_student_progress(p_student);
  select * into sp from public.student_progress where student_id = p_student for update;
  if (select count(*) from public.student_juz_completions where student_id = p_student) >= 30 then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'juz_already_confirmed'));
  end if;
  if not sp.juz_completion_pending then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'juz_not_complete'));
  end if;
  v_excess := sp.quarters_in_current_juz - sp.juz_limit_quarters;
  if p_carry_quarters is null or p_carry_quarters < 0 or p_carry_quarters > v_excess then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('carry_quarters'), 'max', v_excess));
  end if;
  begin
    insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by)
    values (p_student, sp.center_id, sp.current_juz, sp.total_new_quarters, p_carry_quarters, (select auth.uid()));
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'juz_already_confirmed'));
  end;
  perform private.recompute_student_progress(p_student);
  return (select to_jsonb(x) from public.student_progress x where x.student_id = p_student);
end
$function$;

CREATE OR REPLACE FUNCTION public.create_work(p_student uuid, p_circle uuid, p_kind text, p_quarters numeric, p_work_date date DEFAULT NULL::date, p_start_idx integer DEFAULT NULL::integer, p_end_idx integer DEFAULT NULL::integer, p_note text DEFAULT NULL::text, p_fulfills uuid DEFAULT NULL::uuid, p_teacher uuid DEFAULT NULL::uuid, p_client_op_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$ select private.create_work(p_student, p_circle, p_work_date, p_kind, p_quarters, p_start_idx, p_end_idx, p_note, p_fulfills, p_teacher, p_client_op_id) $function$;

CREATE OR REPLACE FUNCTION public.update_work(p_work uuid, p_expected_version integer, p_quarters numeric DEFAULT NULL::numeric, p_start_idx integer DEFAULT NULL::integer, p_end_idx integer DEFAULT NULL::integer, p_clear_position boolean DEFAULT false, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$ select private.update_work(p_work, p_quarters, p_start_idx, p_end_idx, p_clear_position, p_note, p_expected_version) $function$;

CREATE OR REPLACE FUNCTION public.confirm_juz_completion(p_student uuid, p_carry_quarters numeric DEFAULT 0)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$ select private.confirm_juz_completion(p_student, p_carry_quarters) $function$;

CREATE OR REPLACE FUNCTION private.import_student_work(p_center uuid, p_file_sha256 text, p_rows jsonb, p_dry_run boolean, p_allow_duplicate_file boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r jsonb;
  v_errors jsonb := '[]';
  v_seen text[] := '{}';
  v_key text;
  v_student uuid;
  v_circle uuid;
  v_quarters numeric;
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
      v_quarters := (r ->> 'quarters')::numeric;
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
    perform private.create_work_core(v_student, v_circle, (r ->> 'work_date')::date, r ->> 'kind', (r ->> 'quarters')::numeric,
                                     null, null, r ->> 'note', null, null, null, v_job);
  end loop;
  return jsonb_build_object('applied', true, 'job_id', v_job, 'errors', '[]'::jsonb, 'count', v_n);
end
$function$;

CREATE OR REPLACE FUNCTION private.set_student_details(p_student uuid, p_full_name text, p_birth_date date, p_gender text, p_national_id text, p_curriculum text, p_delivery_mode text, p_memorized_juz integer, p_whatsapp text, p_plan_quarters numeric, p_plan_month date, p_ahkam text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.students;
  d public.student_details;
  pr public.profiles;
  v_wa text := nullif(btrim(p_whatsapp), '');
  v_birth date := p_birth_date;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('students.manage', s.home_center_id);
  -- من لا يرى الحقول الشخصية (students.read_pii) لا يمسحها بإرسال قيمة فارغة: تبقى كما هي
  -- D82: رقم الهوية لا يُكتب هنا (المسار المشفّر وحده)؛ p_national_id يُتجاهل
  if not private.has_student_perm('students.read_pii', p_student) then
    select * into d from public.student_details where student_id = p_student;
    select * into pr from public.profiles where id = s.profile_id;
    if p_whatsapp is null then v_wa := d.whatsapp; end if;
    if p_birth_date is null then v_birth := pr.birth_date; end if;
  end if;
  if p_full_name is null or char_length(btrim(p_full_name)) < 2 or p_gender not in ('m', 'f')
     or (p_ahkam is not null and not p_ahkam <@ array['arabic_reading', 'qualifying', 'advanced', 'sanad_qualification', 'sanad', 'qiraat']) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name', 'gender', 'ahkam_courses')));
  end if;
  begin
    update public.profiles set full_name = btrim(p_full_name), birth_date = v_birth, gender = p_gender
    where id = s.profile_id;
    insert into public.student_details (student_id, curriculum, delivery_mode, memorized_juz, whatsapp, plan_quarters, plan_month, ahkam_courses)
    values (p_student, nullif(p_curriculum, ''), nullif(p_delivery_mode, ''), p_memorized_juz, v_wa, p_plan_quarters,
            case when p_plan_month is null then null else date_trunc('month', p_plan_month)::date end, coalesce(p_ahkam, '{}'))
    on conflict (student_id) do update set curriculum = excluded.curriculum, delivery_mode = excluded.delivery_mode,
      memorized_juz = excluded.memorized_juz, whatsapp = excluded.whatsapp, plan_quarters = excluded.plan_quarters, plan_month = excluded.plan_month,
      ahkam_courses = excluded.ahkam_courses;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('curriculum', 'delivery_mode', 'memorized_juz', 'whatsapp', 'plan', 'national_id', 'birth_date')));
  end;
  return private.get_student_details(p_student);
end
$function$;

CREATE OR REPLACE FUNCTION public.set_student_details(p_student uuid, p_full_name text, p_birth_date date, p_gender text, p_national_id text, p_curriculum text, p_delivery_mode text, p_memorized_juz integer, p_whatsapp text, p_plan_quarters numeric, p_plan_month date, p_ahkam text[])
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$ select private.set_student_details(p_student, p_full_name, p_birth_date, p_gender, p_national_id, p_curriculum, p_delivery_mode, p_memorized_juz, p_whatsapp, p_plan_quarters, p_plan_month, p_ahkam) $function$;

revoke all on function
  private.create_work_core(uuid, uuid, date, text, numeric, integer, integer, text, uuid, uuid, uuid, uuid),
  private.create_work(uuid, uuid, date, text, numeric, integer, integer, text, uuid, uuid, uuid),
  private.update_work(uuid, numeric, integer, integer, boolean, text, integer),
  private.confirm_juz_completion(uuid, numeric),
  private.set_student_details(uuid, text, date, text, text, text, text, integer, text, numeric, date, text[]),
  public.create_work(uuid, uuid, text, numeric, date, integer, integer, text, uuid, uuid, uuid),
  public.update_work(uuid, integer, numeric, integer, integer, boolean, text),
  public.confirm_juz_completion(uuid, numeric),
  public.set_student_details(uuid, text, date, text, text, text, text, integer, text, numeric, date, text[])
  from public, anon;
grant execute on function
  private.create_work(uuid, uuid, date, text, numeric, integer, integer, text, uuid, uuid, uuid),
  private.update_work(uuid, numeric, integer, integer, boolean, text, integer),
  private.confirm_juz_completion(uuid, numeric),
  private.set_student_details(uuid, text, date, text, text, text, text, integer, text, numeric, date, text[]),
  public.create_work(uuid, uuid, text, numeric, date, integer, integer, text, uuid, uuid, uuid),
  public.update_work(uuid, integer, numeric, integer, integer, boolean, text),
  public.confirm_juz_completion(uuid, numeric),
  public.set_student_details(uuid, text, date, text, text, text, text, integer, text, numeric, date, text[])
  to authenticated;
