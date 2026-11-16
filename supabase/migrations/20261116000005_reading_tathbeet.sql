-- D104 (3/3): القراءة العربية (كتاب ثابت 42 صفحة) والتثبيت (صفحات بكسور حرة) كأنواع عمل، وتقدم كل برنامج تلقائياً.
-- القراءة: من صفحة إلى صفحة (تخزَّن في start_idx/end_idx بمدى 1..42) ويُحسب ما غُطّي من الكتاب بلا تكرار ونسبة الإنجاز والإتمام.
-- التثبيت: مقدار حر بالصفحات يُحوَّل لنسبة من أجزاء القرآن (604 صفحة).

alter table public.student_work drop constraint student_work_kind_check;
alter table public.student_work add constraint student_work_kind_check
  check (kind = any (array['new_memorization', 'review', 'new_assignment', 'reading', 'tathbeet']));
alter table public.student_work add constraint student_work_reading_pages_check
  check (kind <> 'reading' or (start_idx is not null and end_idx <= 42));

create table public.student_program_progress (
  student_id uuid not null references public.students (id),
  program text not null check (program in ('arabic_reading', 'tathbeet')),
  center_id uuid not null references public.centers (id),
  pages_done numeric(9,3) not null default 0,
  total_pages numeric(9,3) not null,
  percent numeric(6,2) not null default 0,
  last_page smallint,
  sessions int not null default 0,
  last_work_date date,
  completed_at date,
  recomputed_at timestamptz not null default now(),
  primary key (student_id, program)
);
comment on table public.student_program_progress is 'القراءة: صفحات الكتاب المغطاة بلا تكرار من 42. التثبيت: مجموع الصفحات من 604';
alter table public.student_program_progress enable row level security;
alter table public.student_program_progress force row level security;
create policy student_program_progress_select on public.student_program_progress for select to authenticated
  using (private.has_student_perm('recitation.read', student_id));
revoke all on public.student_program_progress from public, anon, authenticated;
grant select on public.student_program_progress to authenticated;

create function private.recompute_program_progress(p_student uuid, p_program text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_done numeric;
  v_total numeric;
  v_last_page smallint;
  v_sessions int;
  v_last date;
  v_prev date;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  if p_program = 'arabic_reading' then
    v_total := 42;
    select count(distinct g), max(g) into v_done, v_last_page
    from public.student_work w, lateral generate_series(w.start_idx::int, w.end_idx::int) g
    where w.student_id = p_student and w.kind = 'reading' and w.voided_at is null;
    select count(*), max(work_date) into v_sessions, v_last from public.student_work where student_id = p_student and kind = 'reading' and voided_at is null;
  else
    v_total := 604;
    select coalesce(sum(quarters) / 4, 0) into v_done from public.student_work where student_id = p_student and kind = 'tathbeet' and voided_at is null;
    select count(*), max(work_date) into v_sessions, v_last from public.student_work where student_id = p_student and kind = 'tathbeet' and voided_at is null;
  end if;
  v_done := coalesce(v_done, 0);
  select completed_at into v_prev from public.student_program_progress where student_id = p_student and program = p_program;
  insert into public.student_program_progress (student_id, program, center_id, pages_done, total_pages, percent, last_page, sessions, last_work_date, completed_at, recomputed_at)
  values (p_student, p_program, s.home_center_id, v_done, v_total, least(100, round(v_done * 100 / v_total, 2)), v_last_page, coalesce(v_sessions, 0), v_last,
          case when v_done >= v_total then coalesce(v_prev, v_last, current_date) end, now())
  on conflict (student_id, program) do update set
    center_id = excluded.center_id, pages_done = excluded.pages_done, total_pages = excluded.total_pages, percent = excluded.percent,
    last_page = excluded.last_page, sessions = excluded.sessions, last_work_date = excluded.last_work_date,
    completed_at = excluded.completed_at, recomputed_at = excluded.recomputed_at;
end
$$;

create function private.trg_recompute_program_progress() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.kind in ('reading', 'tathbeet') then
    perform private.recompute_program_progress(new.student_id, case new.kind when 'reading' then 'arabic_reading' else 'tathbeet' end);
  end if;
  return new;
end
$$;
create trigger trg_recompute_program_progress after insert or update on public.student_work
  for each row execute function private.trg_recompute_program_progress();
revoke all on function private.recompute_program_progress(uuid, text), private.trg_recompute_program_progress() from public, anon, authenticated;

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
  if p_kind not in ('new_memorization', 'review', 'new_assignment', 'reading', 'tathbeet') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  -- القراءة العربية: صفحات الكتاب (42) من صفحة إلى صفحة، والمقدار = عدد صفحاتها (D104)
  if p_kind = 'reading' then
    if p_start_idx is null or p_end_idx is null or p_start_idx < 1 or p_end_idx > 42 or p_end_idx < p_start_idx then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx'), 'max', 42));
    end if;
    p_quarters := (p_end_idx - p_start_idx + 1) * 4;
  elsif p_kind = 'tathbeet' and (p_start_idx is not null or p_end_idx is not null) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx')));
  end if;
  v_max := coalesce((select (settings ->> 'max_quarters')::int from public.centers where id = c.center_id), 80);
  if p_quarters is null or p_quarters <= 0 or (p_quarters > v_max and p_kind <> 'reading') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters'), 'max', v_max));
  end if;
  if (p_start_idx is null) <> (p_end_idx is null) or (p_start_idx is not null and (p_start_idx not between 1 and 6236 or p_end_idx not between p_start_idx and 6236)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx')));
  end if;

  -- نوع العمل يطابق برنامج الطالب في هذه الحلقة (D104): حفظ ومراجعة لبرنامج التحفيظ، وقراءة وتثبيت لبرنامجيهما
  if exists (select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle and e.status = 'active')
     and not exists (
       select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle and e.status = 'active'
         and coalesce(e.program, 'hifz') = case p_kind when 'reading' then 'arabic_reading' when 'tathbeet' then 'tathbeet' else 'hifz' end) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_kind_not_in_student_program'));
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
  if p_import_job is null and p_kind in ('new_memorization', 'review', 'reading', 'tathbeet') and exists (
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
