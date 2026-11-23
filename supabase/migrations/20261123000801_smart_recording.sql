-- D161 (spec/66، المرحلة س-ب): تسجيل أذكى للحفظ. لا يغيّر الاتجاه المخزَّن لأي طالب (asc = من الفاتحة 1←30، desc = من الجزء 30 نزولاً)؛
-- وتسميتهما المعروضة عُكست في الواجهتين بقرار المالك (ق-1).
-- 1) حدود الأجزاء الثلاثين (مصحف المدينة برواية حفص) بفهرس الآية العام 1..6236.
-- 2) الموضع التالي للحفظ الجديد (توضيح المالك): الآيات داخل السورة بترتيبها دائماً، والسور في اتجاه الطالب:
--    asc «تنازلي» من الفاتحة: بعد آخر السورة أول التي تليها؛ desc «تصاعدي» من الناس: بعد آخر السورة أول التي قبلها
--    (النازعات 46 ← النبأ 1، والنبأ 40 ← المرسلات 1، والإنسان 25 ← 26).
--    والنطاق في «تصاعدي» قد يعبر إلى سورة قبله (من العاديات 11 إلى القدر 1): آياته باقي سورة البداية، والسور بينهما، وأول سورة النهاية.
-- 3) لا حد 20 صفحة (ق-3): يبقى حد معقول 604 صفحات (2416 ربعاً)، والتنبيه عند 20 صفحة في الواجهة.
-- 4) خريطة المصحف (ق-4): نسبة كل جزء من نطاقات الحفظ الجديد المسجلة، والمحفوظ قبل الالتحاق، وخيار عرضه.

create function private.juz_start(p_juz integer) returns integer
language sql immutable set search_path = '' as $$
  select (array[1,149,260,386,517,641,751,900,1042,1201,1328,1479,1649,1803,2030,2215,2484,2674,2876,3215,3386,3564,3733,4090,4265,4511,4706,5105,5242,5673])[p_juz]
$$;

create function private.juz_end(p_juz integer) returns integer
language sql immutable set search_path = '' as $$
  select case when p_juz = 30 then 6236 else private.juz_start(p_juz + 1) - 1 end
$$;

create function private.juz_of_idx(p_idx integer) returns integer
language sql immutable set search_path = '' as $$
  select max(j) from generate_series(1, 30) j where private.juz_start(j) <= p_idx
$$;

-- سورة الآية، ونطاق صالح (داخل سورة بترتيبها، أو عابر إلى سورة بعدها أو قبلها)
create function private.surah_of_idx(p_idx integer) returns integer
language sql stable set search_path = '' as $$
  select r.number from ref.surahs r where p_idx between r.first_index and r.last_index
$$;

create function private.quran_range_ok(p_start integer, p_end integer) returns boolean
language sql stable set search_path = '' as $$
  select p_start between 1 and 6236 and p_end between 1 and 6236
     and (private.surah_of_idx(p_start) <> private.surah_of_idx(p_end) or p_end >= p_start)
$$;

-- آيات النطاق: متصل إن كان بترتيب المصحف، وفي «تصاعدي» العابر إلى سورة قبله: باقي البداية والسور بينهما وأول النهاية
create function private.range_ayahs(p_start integer, p_end integer) returns setof integer
language sql stable set search_path = '' as $$
  select a from generate_series(p_start, p_end) a where p_end >= p_start
  union all
  select a from ref.surahs r cross join lateral generate_series(r.first_index::int, r.last_index::int) a
   where p_end < p_start and r.number between private.surah_of_idx(p_end) and private.surah_of_idx(p_start)
     and not (r.number = private.surah_of_idx(p_start) and a < p_start)
     and not (r.number = private.surah_of_idx(p_end) and a > p_end)
$$;

-- الآية التالية بعد p_end في اتجاه الطالب: داخل السورة التالية دائماً، وبعد آخرها أول السورة التالية (asc) أو السابقة (desc)
create function private.next_ayah_idx(p_end integer, p_direction text) returns integer
language sql stable set search_path = '' as $$
  select case
    when p_end is null or p_end < 1 or p_end > 6236 then null
    when p_end < (select r.last_index from ref.surahs r where r.number = private.surah_of_idx(p_end)) then p_end + 1
    when p_direction = 'desc' then (select r.first_index from ref.surahs r where r.number = case when private.surah_of_idx(p_end) = 1 then 114 else private.surah_of_idx(p_end) - 1 end)
    else case when p_end = 6236 then 1 else p_end + 1 end
  end
$$;

-- بداية جزء لمن لا سجل له: من الفاتحة أول الجزء؛ ومن الناس أول آخر سورة فيه (الجزء 30 ← الناس 1، والجزء 29 ← المرسلات 1)
create function private.juz_entry_idx(p_juz integer, p_direction text) returns integer
language sql stable set search_path = '' as $$
  select case when p_direction = 'desc'
    then greatest(private.juz_start(p_juz), (select r.first_index from ref.surahs r where r.number = private.surah_of_idx(private.juz_end(p_juz))))
    else private.juz_start(p_juz) end
$$;

-- بداية الحفظ الجديد التالي للطالب: بعد آخر نطاق حفظ جديد مسجَّل، وإلا أول جزء البداية
create function private.next_work_start(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_dir text;
  v_start_juz int;
  v_last int;
  v_idx int;
begin
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  select sp.direction, sp.start_juz into v_dir, v_start_juz from public.student_progress sp where sp.student_id = p_student;
  select w.end_idx into v_last from public.student_work w
   where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.end_idx is not null
   order by w.work_date desc, w.created_at desc limit 1;
  v_idx := coalesce(private.next_ayah_idx(v_last, coalesce(v_dir, 'asc')), private.juz_entry_idx(coalesce(v_start_juz, case when v_dir = 'desc' then 30 else 1 end), coalesce(v_dir, 'asc')));
  return jsonb_build_object('start_idx', v_idx, 'juz', private.juz_of_idx(v_idx), 'direction', coalesce(v_dir, 'asc'), 'last_end_idx', v_last);
end
$$;

-- نسبة كل جزء من نطاقات الحفظ الجديد المسجلة (اتحاد النطاقات)، والمحفوظ قبل الالتحاق، وخيار عرضه
create function private.student_quran_map(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_dir text;
  v_prev int;
begin
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  select coalesce(sp.direction, 'asc') into v_dir from public.student_progress sp where sp.student_id = p_student;
  select least(greatest(coalesce(d.memorized_juz, 0), 0), 30) into v_prev from public.student_details d where d.student_id = p_student;
  return jsonb_build_object(
    'direction', coalesce(v_dir, 'asc'),
    'previous_style', coalesce((select value ->> 'previous_style' from public.app_settings where key = 'quran_map'), 'distinct'),
    -- أول N جزءاً في اتجاه الطالب: من الفاتحة 1..N، ومن الجزء 30 نزولاً 30..31-N
    'previous', coalesce((select jsonb_agg(case when coalesce(v_dir, 'asc') = 'desc' then 31 - k else k end order by k)
                            from generate_series(1, coalesce(v_prev, 0)) k), '[]'),
    'juz', coalesce((
      select jsonb_agg(jsonb_build_object('juz', j, 'covered', x.covered, 'total', private.juz_end(j) - private.juz_start(j) + 1,
                                          'percent', round(100.0 * x.covered / (private.juz_end(j) - private.juz_start(j) + 1))) order by j)
        from generate_series(1, 30) j
        cross join lateral (
          select count(distinct a)::int as covered
            from public.student_work w
            cross join lateral private.range_ayahs(w.start_idx, w.end_idx) a
           where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null
             and w.start_idx is not null and w.end_idx is not null
             and a between private.juz_start(j) and private.juz_end(j)) x
       where x.covered > 0), '[]'));
end
$$;

revoke all on function private.juz_start(integer), private.juz_end(integer), private.juz_of_idx(integer), private.next_ayah_idx(integer, text), private.surah_of_idx(integer), private.quran_range_ok(integer, integer), private.range_ayahs(integer, integer), private.juz_entry_idx(integer, text) from public, anon;
grant execute on function private.juz_start(integer), private.juz_end(integer), private.juz_of_idx(integer), private.next_ayah_idx(integer, text), private.surah_of_idx(integer), private.quran_range_ok(integer, integer), private.range_ayahs(integer, integer), private.juz_entry_idx(integer, text) to authenticated;
revoke all on function private.next_work_start(uuid), private.student_quran_map(uuid) from public, anon;
grant execute on function private.next_work_start(uuid), private.student_quran_map(uuid) to authenticated;
create function public.next_work_start(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.next_work_start(p_student) $$;
create function public.student_quran_map(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.student_quran_map(p_student) $$;
revoke all on function public.next_work_start(uuid), public.student_quran_map(uuid) from public, anon;
grant execute on function public.next_work_start(uuid), public.student_quran_map(uuid) to authenticated;

-- خيار عرض «المحفوظ قبل الالتحاق» على الخريطة: distinct (لون مستقل) أو confirmed (كالمؤكَّد)
insert into public.app_settings (key, value) values ('quran_map', '{"previous_style": "distinct"}') on conflict (key) do nothing;

-- ق-3: لا حد 20 صفحة؛ حد معقول 604 صفحات (2416 ربعاً) ويُنبَّه في الواجهة عند 20 صفحة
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
  v_max := 2416; -- D161: لا حد 20 صفحة (التنبيه في الواجهة)، وحد معقول 604 صفحات
  if p_quarters is null or p_quarters <= 0 or (p_quarters > v_max and p_kind <> 'reading') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters'), 'max', v_max));
  end if;
  if (p_start_idx is null) <> (p_end_idx is null) or (p_start_idx is not null and (not private.quran_range_ok(p_start_idx, p_end_idx))) then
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

  -- باسم الفاعل: إسناد العمل إلى معلم غيره لمن يملك recitation.edit_any فقط، وإلا تجاوز المعلم شرط إقراره بحضور زميله (D152)
  if p_teacher is not null and p_teacher is distinct from v_actor then
    perform private.require_circle_perm('recitation.edit_any', p_circle);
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
$function$

;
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
  v_max := 2416; -- D161: لا حد 20 صفحة (التنبيه في الواجهة)، وحد معقول 604 صفحات
  if p_quarters is not null and (p_quarters <= 0 or p_quarters > v_max) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters'), 'max', v_max));
  end if;
  if coalesce(p_clear_position, false) then
    v_start := null; v_end := null;
  elsif p_start_idx is not null or p_end_idx is not null then
    if p_start_idx is null or p_end_idx is null or not private.quran_range_ok(p_start_idx, p_end_idx) then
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
$function$

;

-- اتجاه الطالب ونقطة بدايته في بيانات اليوم ولقطة التطبيق، ليحسب الواجهتان الموضع التالي باتجاهه (ب-2)
CREATE OR REPLACE FUNCTION private.list_circle_day(p_circle uuid, p_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c public.circles;
  v_date date;
  v_actor uuid := (select auth.uid());
  v_blocked boolean;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  v_date := coalesce(p_date, private.center_today(c.center_id));
  v_blocked := private.teaches_circle_for(v_actor, p_circle)
    and not private.has_permission('work.record_past_day', c.center_id)
    and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused'));
  return jsonb_build_object(
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id),
    'date', v_date,
    'attendance_required', v_blocked,
    'scheduled', exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from v_date)::smallint
                         and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date)),
    'cancelled', exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = v_date),
    'closed', private.is_day_closed(c.center_id, c.id, v_date),
    'students', case when v_blocked then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'name', p.full_name,
        'program', e.program,
        'program_info', (select jsonb_build_object('name', h.name, 'measure', h.measure, 'book_title', h.book_title, 'book_pages', h.book_pages)
                         from public.hifz_programs h where h.code = e.program),
        'program_progress', (select jsonb_build_object('pages_done', pp.pages_done, 'total_pages', pp.total_pages, 'percent', pp.percent,
                               'last_page', pp.last_page, 'sessions', pp.sessions, 'completed_at', pp.completed_at)
                             from public.student_program_progress pp where pp.student_id = s.id and pp.program = e.program),
        'progress', (select jsonb_build_object('current_juz', sp.current_juz, 'quarters_in_current_juz', sp.quarters_in_current_juz,
                       'juz_limit_quarters', sp.juz_limit_quarters, 'juz_completion_pending', sp.juz_completion_pending,
                       'total_new_quarters', sp.total_new_quarters, 'direction', sp.direction, 'start_juz', sp.start_juz) from public.student_progress sp where sp.student_id = s.id),
        'attendance', (select jsonb_build_object('status', sa.status, 'note', sa.note, 'version', sa.version) from public.student_attendance sa
                       where sa.student_id = s.id and sa.circle_id = c.id and sa.work_date = v_date),
        'work', (select coalesce(jsonb_agg(to_jsonb(w) order by w.entered_at), '[]') from public.student_work w
                 where w.student_id = s.id and w.circle_id = c.id and w.work_date = v_date and w.voided_at is null),
        'open_assignments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'work_date', a.work_date, 'quarters', a.quarters, 'note', a.note) order by a.work_date), '[]')
                             from public.student_work a where a.student_id = s.id and a.kind = 'new_assignment' and a.voided_at is null
                             and not exists (select 1 from public.student_work f where f.fulfills_id = a.id and f.voided_at is null))
      ) order by p.full_name), '[]')
      from public.enrollments e
      join public.students s on s.id = e.student_id
      join public.profiles p on p.id = s.profile_id
      where e.circle_id = c.id and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)) end);
end
$function$

;
CREATE OR REPLACE FUNCTION private.teacher_offline_snapshot(p_device uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := (select auth.uid());
  v_center uuid;
  v_today date;
  v_from date;
  v_to date;
  d public.devices;
  v_exams jsonb;
begin
  if v_actor is null or not private.actor_ok(v_actor) or not private.role_scope_allows('teacher', 'teacher_attendance.record', 'self') then
    perform private.raise_error('forbidden');
  end if;
  v_center := private.teacher_home_center(v_actor);
  if v_center is null then perform private.raise_error('forbidden'); end if;
  if p_device is not null then
    select * into d from public.devices where id = p_device and user_id = v_actor for update;
    if not found then perform private.raise_error('not_found'); end if;
    if d.revoked_at is not null then perform private.raise_error('device_revoked'); end if;
    update public.devices set sync_anchor_at = now(), last_seen_at = now() where id = p_device;
  end if;
  v_today := private.center_today(v_center);
  v_from := v_today - 21;
  v_to := v_today + 14;

  select coalesce(jsonb_agg(jsonb_build_object('exam', x, 'sheet', private.get_exam_scoring_sheet((x ->> 'id')::uuid))), '[]')
    into v_exams
    from jsonb_array_elements(private.my_exams_to_score(100, null) -> 'items') x;

  return jsonb_build_object(
    'generated_at', now(),
    'today', v_today,
    'center_id', v_center,
    'backdate_days', private.teacher_backdate_days(v_center),
    'offline_max_days', 14,
    'can_record_past_day', private.has_permission('work.record_past_day', v_center),
    'teacher_attendance', (
      select coalesce(jsonb_agg(jsonb_build_object('id', ta.id, 'work_date', ta.work_date, 'status', ta.status) order by ta.work_date), '[]')
      from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date >= v_from),
    'circles', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id,
        'teaching', (select jsonb_agg(jsonb_build_object('valid_from', ct.valid_from, 'valid_to', ct.valid_to))
                     from public.circle_teachers ct where ct.circle_id = c.id and ct.user_id = v_actor
                       and (ct.valid_to is null or ct.valid_to >= v_from)),
        'slots', (select coalesce(jsonb_agg(jsonb_build_object('weekday', sl.weekday, 'valid_from', sl.valid_from, 'valid_to', sl.valid_to)), '[]')
                  from public.circle_schedule_slots sl where sl.circle_id = c.id and (sl.valid_to is null or sl.valid_to >= v_from)),
        'cancellations', (select coalesce(jsonb_agg(jsonb_build_object('work_date', x.work_date, 'reason', x.reason)), '[]')
                          from public.circle_cancellations x where x.circle_id = c.id and x.work_date between v_from and v_to),
        'closed_days', (select coalesce(jsonb_agg(g::date), '[]') from generate_series(v_from, v_to, interval '1 day') g
                        where private.is_day_closed(c.center_id, c.id, g::date)),
        'students', (
          select coalesce(jsonb_agg(jsonb_build_object(
            'student_id', s.id, 'name', p.full_name, 'start_date', e.start_date, 'end_date', e.end_date,
            'program', e.program,
            'program_info', (select jsonb_build_object('name', h.name, 'measure', h.measure, 'book_title', h.book_title, 'book_pages', h.book_pages)
                             from public.hifz_programs h where h.code = e.program),
            'program_progress', (select jsonb_build_object('pages_done', pp.pages_done, 'total_pages', pp.total_pages, 'percent', pp.percent,
                                   'last_page', pp.last_page, 'sessions', pp.sessions, 'completed_at', pp.completed_at)
                                 from public.student_program_progress pp where pp.student_id = s.id and pp.program = e.program),
            'progress', (select jsonb_build_object('current_juz', sp.current_juz, 'quarters_in_current_juz', sp.quarters_in_current_juz,
                           'juz_limit_quarters', sp.juz_limit_quarters, 'juz_completion_pending', sp.juz_completion_pending,
                           'total_new_quarters', sp.total_new_quarters, 'direction', sp.direction, 'start_juz', sp.start_juz) from public.student_progress sp where sp.student_id = s.id),
            'open_assignments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'work_date', a.work_date, 'quarters', a.quarters, 'note', a.note) order by a.work_date), '[]')
                                 from public.student_work a where a.student_id = s.id and a.kind = 'new_assignment' and a.voided_at is null
                                 and not exists (select 1 from public.student_work f where f.fulfills_id = a.id and f.voided_at is null))
          ) order by p.full_name), '[]')
          from public.enrollments e
          join public.students s on s.id = e.student_id
          join public.profiles p on p.id = s.profile_id
          where e.circle_id = c.id and (e.end_date is null or e.end_date >= v_from)),
        'attendance', (select coalesce(jsonb_agg(jsonb_build_object('student_id', sa.student_id, 'work_date', sa.work_date, 'status', sa.status,
                                                                   'note', sa.note, 'version', sa.version)), '[]')
                       from public.student_attendance sa where sa.circle_id = c.id and sa.work_date >= v_from),
        'work', (select coalesce(jsonb_agg(to_jsonb(w) order by w.entered_at), '[]') from public.student_work w
                 where w.circle_id = c.id and w.work_date >= v_from and w.voided_at is null)
      ) order by c.name), '[]')
      from public.circles c
      where c.active
        and exists (select 1 from public.center_memberships m where m.user_id = v_actor and m.center_id = c.center_id and m.role = 'teacher' and m.active)
        and exists (select 1 from public.circle_teachers ct where ct.circle_id = c.id and ct.user_id = v_actor
                      and (ct.valid_to is null or ct.valid_to >= v_from))),
    'exams', v_exams);
end
$function$

;

-- خيار عرض «المحفوظ قبل الالتحاق» على الخريطة (ق-4): لمن يدير الإعدادات
create function private.set_quran_map_settings(p_previous_style text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  if p_previous_style is null or p_previous_style not in ('distinct', 'confirmed') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('previous_style')));
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('quran_map', jsonb_build_object('previous_style', p_previous_style), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return jsonb_build_object('previous_style', p_previous_style);
end
$$;
revoke all on function private.set_quran_map_settings(text) from public, anon;
grant execute on function private.set_quran_map_settings(text) to authenticated;
create function public.set_quran_map_settings(p_previous_style text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_quran_map_settings(p_previous_style) $$;
revoke all on function public.set_quran_map_settings(text) from public, anon;
grant execute on function public.set_quran_map_settings(text) to authenticated;

create function private.quran_map_settings() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select value from public.app_settings where key = 'quran_map'), '{"previous_style": "distinct"}'::jsonb)
$$;
revoke all on function private.quran_map_settings() from public, anon;
grant execute on function private.quran_map_settings() to authenticated;
create function public.quran_map_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.quran_map_settings() $$;
revoke all on function public.quran_map_settings() from public, anon;
grant execute on function public.quran_map_settings() to authenticated;

-- نطاق «تصاعدي» العابر إلى سورة قبله ينتهي قبل بدايته في المصحف: قيد الجدول للقراءة من كتاب (صفحات) وحدها،
-- ونطاقات المصحف تتحقق منها الدالتان بـ private.quran_range_ok (داخل السورة بترتيبها)
alter table public.student_work drop constraint student_work_check1;
alter table public.student_work add constraint student_work_range_order_check
  check (start_idx is null or kind <> 'reading' or start_idx <= end_idx);
