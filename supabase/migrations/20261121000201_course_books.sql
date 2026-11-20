-- D142 (بطلب المالك 2026-11-21: «الدورة عبارة عن دورة حضور وغياب زائد كتاب»؛ يعدّل D62): لكل دورة في الكتالوج كتاب معتمد
-- باسمه وعدد صفحاته، ويُقاس تقدم الطالب بالصفحات التي أنجزها منه. يُستعمل المسار القائم لبرامج التحفيظ ذات الكتاب (D128) كما هو:
-- كتاب الدورة برنامج «كتاب» مرتبط بها (hifz_programs.course_program_id، لا يظهر في قوائم برامج التحفيظ)، وتسجيلات طلاب الدورة تحمله،
-- فتعمل «القراءة» من صفحة إلى صفحة، ونسبة الإنجاز، وتقرير الشهر، وتطبيق المعلم بلا مسار جديد. وتعديل عدد الصفحات لا ينزل عن أعلى صفحة سُجّلت.

alter table public.hifz_programs add column course_program_id uuid unique references public.programs (id);

-- رمز برنامج كتاب الدورة لحلقة دورة (أو null إن لم يُحدَّد لها كتاب)
create function private.course_book_code(p_circle uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select h.code from public.circles c join public.hifz_programs h on h.course_program_id = c.program_id
   where c.id = p_circle and c.type = 'course'
$$;

-- تسجيل طالب في دورة يحمل كتاب دورته (إن وُجد) بدل «لا برنامج»
create or replace function private.enrollments_program_check() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  select * into c from public.circles where id = new.circle_id;
  if c.type = 'course' then
    new.program := (select h.code from public.hifz_programs h where h.course_program_id = coalesce(new.course_program_id, c.program_id));
    return new;
  end if;
  if new.program is null then
    new.program := case when 'hifz' = any (c.programs) then 'hifz' else c.programs[1] end;
  end if;
  if new.program is null or not (new.program = any (c.programs)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
  end if;
  return new;
end
$$;

-- كتاب الدورة: يضبطه من يدير برامج الدورات. الفارغ يزيله إن لم تُسجَّل منه صفحات
create function private.set_course_book(p_program uuid, p_book_title text, p_book_pages int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  g public.programs;
  h public.hifz_programs;
  v_code text;
begin
  select * into g from public.programs where id = p_program for update;
  if not found then perform private.raise_error('not_found'); end if;
  if g.type <> 'course' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_course')); end if;
  if not private.has_permission('circles.manage', null, 'course') then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  select * into h from public.hifz_programs where course_program_id = g.id for update;

  if nullif(btrim(p_book_title), '') is null then
    if h.code is null then return jsonb_build_object('program_id', g.id, 'book_title', null, 'book_pages', null); end if;
    if exists (select 1 from public.student_work w where w.program = h.code) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_book_in_use'));
    end if;
    update public.hifz_programs set course_program_id = null where code = h.code;
    update public.enrollments e set program = null where e.program = h.code;
    delete from public.student_program_progress where program = h.code;
    delete from public.enrollment_program_log where from_program = h.code or to_program = h.code;
    delete from public.hifz_programs where code = h.code;
    return jsonb_build_object('program_id', g.id, 'book_title', null, 'book_pages', null);
  end if;

  if p_book_pages is null or p_book_pages not between 1 and 2000 or char_length(btrim(p_book_title)) not between 2 and 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('book_title', 'book_pages')));
  end if;
  if h.code is null then
    v_code := 'cb_' || coalesce(nullif(regexp_replace(lower(coalesce(g.code, '')), '[^a-z0-9]', '', 'g'), ''), substr(md5(g.id::text), 1, 8));
    if exists (select 1 from public.hifz_programs where code = v_code) then v_code := 'cb_' || substr(md5(g.id::text), 1, 12); end if;
    insert into public.hifz_programs (code, name, measure, book_title, book_pages, active, position, course_program_id, created_by)
    values (v_code, left('كتاب ' || coalesce(g.code || ' ', '') || g.name, 60), 'book', btrim(p_book_title), p_book_pages, false, 1000, g.id, (select auth.uid()))
    returning * into h;
    -- طلاب الدورة الحاليون والسابقون يحملون كتابها (المشغّل يضع الرمز)
    update public.enrollments e set program = h.code
     from public.circles c where c.id = e.circle_id and c.type = 'course' and coalesce(e.course_program_id, c.program_id) = g.id;
  else
    if p_book_pages < coalesce((select max(end_idx) from public.student_work where program = h.code and kind = 'reading' and voided_at is null), 0) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'book_pages_below_recorded'));
    end if;
    update public.hifz_programs set book_title = btrim(p_book_title), book_pages = p_book_pages where code = h.code returning * into h;
    perform private.recompute_program_progress(x.student_id, h.code) from (select distinct student_id from public.student_program_progress where program = h.code) x;
  end if;
  return jsonb_build_object('program_id', g.id, 'book_title', h.book_title, 'book_pages', h.book_pages, 'code', h.code);
end
$$;

create function public.set_course_book(p_program uuid, p_book_title text, p_book_pages int default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_course_book(p_program, p_book_title, p_book_pages) $$;
revoke all on function private.course_book_code(uuid), private.set_course_book(uuid, text, int), public.set_course_book(uuid, text, int) from public, anon;
grant execute on function private.course_book_code(uuid), private.set_course_book(uuid, text, int), public.set_course_book(uuid, text, int) to authenticated;

-- تسجيل العمل: الدورة تقبل «قراءة» من كتابها فقط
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
  -- الدورة: حضور وغياب وكتابها المعتمد (D142، يعدّل D62): يُسجَّل لها «قراءة» من صفحة إلى صفحة من كتاب الدورة فقط، ولا حفظ ولا مراجعة
  if c.type = 'course' and (p_kind <> 'reading' or private.course_book_code(c.id) is null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', case when p_kind = 'reading' then 'course_has_no_book' else 'course_has_no_work_log' end));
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
  -- برنامج بكتاب (القراءة العربية 42 وغيره، D128): صفحات كتاب برنامج الطالب من صفحة إلى صفحة، والمقدار = عدد صفحاتها (D104)
  if p_kind = 'reading' then
    if p_start_idx is null or p_end_idx is null or p_start_idx < 1 or p_end_idx > private.student_book_pages(p_student, p_circle) or p_end_idx < p_start_idx then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx'), 'max', private.student_book_pages(p_student, p_circle)));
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
         and coalesce(private.program_measure(e.program), 'quran') = case p_kind when 'reading' then 'book' when 'tathbeet' then 'pages' else 'quran' end) then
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
