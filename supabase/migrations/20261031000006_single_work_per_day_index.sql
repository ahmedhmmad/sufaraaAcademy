-- D69 في القاعدة نفسها (مراجعة 2026-10-31): «سجل حفظ جديد واحد ومراجعة واحدة للطالب في الحلقة واليوم» كان فحصاً بـ exists
-- داخل create_work_core، فيمر طلبان متزامنان (جهازان، أو نقرتان بمعرّفي عملية مختلفين) معاً. الآن فهرس فريد جزئي يطابق
-- القاعدة كما تطبّقها الدالة: السجلات اليدوية غير الملغاة من النوعين (الاستيراد مستثنى كما في الدالة، والواجبات غير مقيَّدة).

-- 1) السجلات المكررة القائمة (إن وُجدت، من قبل D69 أو من سباق): يبقى أقدمها إدخالاً، ويُلغى الباقي بسبب موثَّق
--    (الإلغاء لا الحذف: يبقى في سجل التعديلات والتدقيق، ويُعاد حساب التقدم بالـ trigger)
with ranked as (
  select id, row_number() over (partition by student_id, circle_id, work_date, kind order by entered_at, created_at, id) as rn
  from public.student_work
  where voided_at is null and import_job_id is null and kind in ('new_memorization', 'review')
)
update public.student_work w
   set voided_at = now(), void_reason = 'D69: سجل مكرر من النوع نفسه في اليوم نفسه (أُلغي عند فرض القاعدة في القاعدة)'
  from ranked r
 where r.id = w.id and r.rn > 1;

-- 2) الفهرس الفريد الجزئي
create unique index student_work_one_kind_per_day on public.student_work (student_id, circle_id, work_date, kind)
  where voided_at is null and import_job_id is null and kind in ('new_memorization', 'review');

-- 3) الدالة: انتهاك الفهرس (طلب متزامن) يظهر بالخطأ نفسه work_already_recorded_today
create or replace function private.create_work_core(
  p_student uuid, p_circle uuid, p_work_date date, p_kind text, p_quarters int,
  p_start_idx int, p_end_idx int, p_note text, p_fulfills uuid, p_teacher uuid, p_client_op_id uuid, p_import_job uuid
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  s public.students;
  w public.student_work;
  v_today date;
  v_date date;
  v_teacher uuid;
  v_max int;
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
  if p_quarters is null or p_quarters < 1 or p_quarters > v_max then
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
$$;
