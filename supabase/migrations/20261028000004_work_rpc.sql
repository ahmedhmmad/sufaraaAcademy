-- 3C: دوال RPC للجدولة وحضور المعلم وأعمال الطلاب والإغلاق والتقدم. أغلفة public بصفة SECURITY INVOKER،
-- والمنطق في private بصفة DEFINER مع فحص صلاحية صريح في أول كل دالة (spec/01 §1.1).

-- إعداد جديد في المراكز: حد إتمام الجزء بالأرباع (80 = 20 صفحة)
create or replace function private.validate_center_settings(p_settings jsonb) returns void
language plpgsql immutable set search_path = ''
as $$
declare k text;
begin
  if jsonb_typeof(p_settings) <> 'object' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings')));
  end if;
  for k in select jsonb_object_keys(p_settings) loop
    if k in ('allow_supervisor_manage', 'quantity_mismatch_alert') then
      if jsonb_typeof(p_settings -> k) <> 'boolean' then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    elsif k in ('recitation_edit_days', 'sync_backdate_days') then
      if jsonb_typeof(p_settings -> k) <> 'number' or (p_settings ->> k)::numeric not between 0 and 90 then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    elsif k in ('max_quarters', 'juz_quarters') then
      if jsonb_typeof(p_settings -> k) <> 'number' or (p_settings ->> k)::numeric not between 4 and 400
         or (p_settings ->> k)::numeric <> trunc((p_settings ->> k)::numeric) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('settings.' || k)));
      end if;
    else
      perform private.raise_error('validation_failed', jsonb_build_object('unknown_setting', k));
    end if;
  end loop;
end
$$;

create function private.require_circle_perm(p_perm text, p_circle uuid) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_circle_perm(p_perm, p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', p_perm));
  end if;
end
$$;

-- ---------------------------------------------------------------- الجدولة
create function private.set_circle_schedule(p_circle uuid, p_weekdays int[], p_valid_from date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_from date;
  d int;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if p_weekdays is null or exists (select 1 from unnest(p_weekdays) w where w is null or w not between 1 and 7) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('weekdays')));
  end if;
  v_from := coalesce(p_valid_from, private.center_today(c.center_id));

  -- أيام أُزيلت: تُغلق من اليوم السابق للسريان (أو تُحذف إن بدأت في اليوم نفسه أو بعده)
  delete from public.circle_schedule_slots
  where circle_id = p_circle and valid_to is null and weekday <> all (p_weekdays) and valid_from >= v_from;
  update public.circle_schedule_slots set valid_to = v_from - 1
  where circle_id = p_circle and valid_to is null and weekday <> all (p_weekdays);
  -- أيام جديدة
  foreach d in array (select coalesce(array_agg(distinct w), '{}') from unnest(p_weekdays) w) loop
    if not exists (select 1 from public.circle_schedule_slots where circle_id = p_circle and weekday = d and valid_to is null) then
      insert into public.circle_schedule_slots (circle_id, weekday, valid_from) values (p_circle, d, v_from);
    end if;
  end loop;
  return jsonb_build_object('circle_id', p_circle,
    'weekdays', (select coalesce(jsonb_agg(weekday order by weekday), '[]') from public.circle_schedule_slots where circle_id = p_circle and valid_to is null));
end
$$;

create function private.cancel_circle_day(p_circle uuid, p_date date, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  x public.circle_cancellations;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if p_date is null or p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date', 'reason')));
  end if;
  if exists (select 1 from public.student_work where circle_id = p_circle and work_date = p_date and voided_at is null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_exists_on_day'));
  end if;
  begin
    insert into public.circle_cancellations (circle_id, work_date, reason) values (p_circle, p_date, btrim(p_reason)) returning * into x;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'already_cancelled'));
  end;
  return to_jsonb(x);
end
$$;

create function private.restore_circle_day(p_circle uuid, p_date date) returns void
language plpgsql security definer set search_path = ''
as $$
declare c public.circles;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  delete from public.circle_cancellations where circle_id = p_circle and work_date = p_date;
  if not found then perform private.raise_error('not_found'); end if;
end
$$;

-- ---------------------------------------------------------------- حضور المعلم
-- مركز المعلم الأساسي (لتوقيت يوم العمل): أقدم عضوية معلم نشطة
create function private.teacher_home_center(p_user uuid) returns uuid
language sql stable security definer set search_path = ''
as $$
  select m.center_id from public.center_memberships m
  where m.user_id = p_user and m.role = 'teacher' and m.active
  order by m.valid_from, m.center_id limit 1
$$;

create function private.record_teacher_attendance(p_client_op_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_center uuid;
  v_today date;
  a public.teacher_attendance;
begin
  if v_actor is null or not private.actor_ok(v_actor)
     or not private.role_scope_allows('teacher', 'teacher_attendance.record', 'self') then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'teacher_attendance.record'));
  end if;
  v_center := private.teacher_home_center(v_actor);
  if v_center is null then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'teacher_attendance.record'));
  end if;
  v_today := private.center_today(v_center);

  select * into a from public.teacher_attendance where user_id = v_actor and work_date = v_today;
  if found then
    return to_jsonb(a) || jsonb_build_object('already_recorded', true);
  end if;
  if not exists (select 1 from private.teacher_due_circles(v_actor, v_today)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_a_work_day'));
  end if;
  if private.is_day_closed(v_center, null, v_today) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'day_closed'));
  end if;
  begin
    insert into public.teacher_attendance (user_id, center_id, work_date, client_op_id)
    values (v_actor, v_center, v_today, p_client_op_id) returning * into a;
  exception when unique_violation then
    -- إعادة دخول متزامنة: السجل الأول هو الرسمي
    select * into a from public.teacher_attendance where user_id = v_actor and work_date = v_today;
    return to_jsonb(a) || jsonb_build_object('already_recorded', true);
  end;
  return to_jsonb(a) || jsonb_build_object('already_recorded', false);
end
$$;

create function private.correct_teacher_attendance(p_user uuid, p_center uuid, p_work_date date, p_status text, p_reason text, p_expected_version int)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare a public.teacher_attendance;
begin
  perform private.require_perm('teacher_attendance.correct', p_center);
  if p_status not in ('present', 'absent', 'excused') or p_reason is null or char_length(btrim(p_reason)) < 3 or p_work_date is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('status', 'reason', 'work_date')));
  end if;
  if p_work_date > private.center_today(p_center) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date')));
  end if;
  if not exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_center and role = 'teacher') then
    perform private.raise_error('not_found');
  end if;
  select * into a from public.teacher_attendance where user_id = p_user and work_date = p_work_date for update;
  if found then
    perform private.check_version(p_expected_version, a.version);
    update public.teacher_attendance set status = p_status, source = 'correction', correction_reason = btrim(p_reason), corrected_by = (select auth.uid())
    where id = a.id returning * into a;
  else
    insert into public.teacher_attendance (user_id, center_id, work_date, status, source, correction_reason, corrected_by)
    values (p_user, p_center, p_work_date, p_status, 'correction', btrim(p_reason), (select auth.uid())) returning * into a;
  end if;
  return to_jsonb(a);
end
$$;

-- حالة أيام معلم في فترة: الغياب مشتق (يوم مجدول بلا حضور وبعده يوم حضور)، أو سجل تصحيح صريح
create function private.list_teacher_attendance(p_user uuid, p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_center uuid := private.teacher_home_center(p_user);
  v_today date;
  v_out jsonb;
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('from', 'to')));
  end if;
  if v_center is null then perform private.raise_error('not_found'); end if;
  if p_user <> v_actor and not exists (
       select 1 from public.center_memberships m where m.user_id = p_user and m.role = 'teacher'
         and private.has_permission('teacher_attendance.read', m.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'teacher_attendance.read'));
  end if;
  if p_user = v_actor and not private.actor_ok(v_actor) then
    perform private.raise_error('forbidden');
  end if;
  v_today := private.center_today(v_center);

  select coalesce(jsonb_agg(row_data order by d), '[]') into v_out
  from (
    select g.d,
      jsonb_build_object(
        'date', g.d,
        'due', due.is_due,
        'recorded_status', ta.status,
        'source', ta.source,
        'status', case
          when ta.id is not null then ta.status
          when not due.is_due then 'not_due'
          when exists (select 1 from public.teacher_attendance l where l.user_id = p_user and l.work_date > g.d and l.status = 'present') then 'absent'
          when g.d = v_today then 'pending'
          else 'unrecorded' end,
        'derived_absence', ta.id is null and due.is_due
          and exists (select 1 from public.teacher_attendance l where l.user_id = p_user and l.work_date > g.d and l.status = 'present')
      ) as row_data
    from generate_series(0, greatest(least(p_to, v_today) - p_from, -1)) as gs(i)
    cross join lateral (select (p_from + gs.i)::date as d) g
    cross join lateral (select exists (select 1 from private.teacher_due_circles(p_user, g.d)) as is_due) due
    left join public.teacher_attendance ta on ta.user_id = p_user and ta.work_date = g.d
  ) x;
  return v_out;
end
$$;

-- يوم المعلم الحالي: حضوره، وحلقاته المجدولة المنعقدة (بعد الحضور فقط تُفتح الأعمال)
create function private.list_teacher_day() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_center uuid;
  v_today date;
  a public.teacher_attendance;
begin
  if v_actor is null or not private.actor_ok(v_actor) or not private.role_scope_allows('teacher', 'teacher_attendance.record', 'self') then
    perform private.raise_error('forbidden');
  end if;
  v_center := private.teacher_home_center(v_actor);
  if v_center is null then perform private.raise_error('forbidden'); end if;
  v_today := private.center_today(v_center);
  select * into a from public.teacher_attendance where user_id = v_actor and work_date = v_today;
  return jsonb_build_object(
    'date', v_today,
    'attendance', case when a.id is null then null else to_jsonb(a) end,
    'work_enabled', a.id is not null and a.status in ('present', 'excused'),
    'circles', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id,
                                                  'closed', private.is_day_closed(c.center_id, c.id, v_today)) order by c.name), '[]')
      from private.teacher_due_circles(v_actor, v_today) d join public.circles c on c.id = d.circle_id),
    'cancelled_circles', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'reason', x.reason) order by c.name), '[]')
      from public.circle_cancellations x join public.circles c on c.id = x.circle_id
      join public.circle_teachers ct on ct.circle_id = c.id and ct.user_id = v_actor and ct.valid_from <= v_today and (ct.valid_to is null or ct.valid_to >= v_today)
      where x.work_date = v_today));
end
$$;

-- ---------------------------------------------------------------- أعمال الطلاب
create function private.work_with_progress(w public.student_work) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select to_jsonb(w) || jsonb_build_object('progress', (select to_jsonb(sp) from public.student_progress sp where sp.student_id = w.student_id))
$$;

-- نواة التسجيل: تُستدعى من create_work (إدخال مباشر) ومن الاستيراد (import_job_id) بالتحققات نفسها
create function private.create_work_core(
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
  if v_date < v_today then
    perform private.require_perm('work.record_past_day', c.center_id);
  end if;

  -- الطالب مسجَّل في الحلقة في ذلك اليوم
  if not exists (select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle
                 and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_not_enrolled_on_date'));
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
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters', 'start_idx', 'end_idx', 'note')));
  end;
  return private.work_with_progress(w);
end
$$;

create function private.create_work(
  p_student uuid, p_circle uuid, p_work_date date, p_kind text, p_quarters int,
  p_start_idx int, p_end_idx int, p_note text, p_fulfills uuid, p_teacher uuid, p_client_op_id uuid
) returns jsonb
language sql security definer set search_path = ''
as $$ select private.create_work_core(p_student, p_circle, p_work_date, p_kind, p_quarters, p_start_idx, p_end_idx, p_note, p_fulfills, p_teacher, p_client_op_id, null) $$;

-- من يعدّل/يلغي سجلاً: المشرف (edit_any) في أي سجل، والمعلم سجلاته هو فقط (أدخلها أو نُسبت إليه)
create function private.authorize_work_change(w public.student_work, p_perm text) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if private.has_circle_perm('recitation.edit_any', w.circle_id) then
    null;
  elsif private.has_circle_perm(p_perm, w.circle_id) and (w.entered_by = v_actor or w.teacher_id = v_actor) then
    null;
  else
    perform private.raise_error('forbidden', jsonb_build_object('permission', p_perm));
  end if;
  if private.is_day_closed(w.center_id, w.circle_id, w.work_date) then
    perform private.require_perm('work.correct_closed_day', w.center_id);
  end if;
end
$$;

create function private.update_work(
  p_work uuid, p_quarters int, p_start_idx int, p_end_idx int, p_clear_position boolean, p_note text, p_expected_version int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  w public.student_work;
  v_max int;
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
  if p_quarters is not null and (p_quarters < 1 or p_quarters > v_max) then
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
$$;

create function private.void_work(p_work uuid, p_reason text, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare w public.student_work;
begin
  select * into w from public.student_work where id = p_work for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.authorize_work_change(w, 'recitation.void');
  perform private.check_version(p_expected_version, w.version);
  if w.voided_at is not null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_is_voided'));
  end if;
  if p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  update public.student_work set voided_at = now(), voided_by = (select auth.uid()), void_reason = btrim(p_reason)
  where id = w.id returning * into w;
  return private.work_with_progress(w);
end
$$;

-- ---------------------------------------------------------------- إتمام الجزء
create function private.confirm_juz_completion(p_student uuid, p_carry_quarters int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  sp public.student_progress;
  v_excess int;
begin
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('juz.confirm_completion', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'juz.confirm_completion'));
  end if;
  perform private.recompute_student_progress(p_student);
  select * into sp from public.student_progress where student_id = p_student for update;
  if not sp.juz_completion_pending then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'juz_not_complete'));
  end if;
  v_excess := sp.quarters_in_current_juz - sp.juz_limit_quarters;
  if p_carry_quarters is null or p_carry_quarters < 0 or p_carry_quarters > v_excess then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('carry_quarters'), 'max', v_excess));
  end if;
  if sp.current_juz >= 30 and exists (select 1 from public.student_juz_completions where student_id = p_student and juz = 30) then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'juz_already_confirmed'));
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
$$;

create function private.set_student_start_juz(p_student uuid, p_juz int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare s public.students;
begin
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('plans.manage', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'plans.manage'));
  end if;
  if p_juz is null or p_juz not between 1 and 30 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('juz')));
  end if;
  if exists (select 1 from public.student_juz_completions where student_id = p_student) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'juz_completions_exist'));
  end if;
  insert into public.student_progress (student_id, center_id, start_juz, current_juz)
  values (p_student, s.home_center_id, p_juz, p_juz)
  on conflict (student_id) do update set start_juz = excluded.start_juz;
  perform private.recompute_student_progress(p_student);
  return (select to_jsonb(x) from public.student_progress x where x.student_id = p_student);
end
$$;

-- ---------------------------------------------------------------- الإغلاق الإداري
create function private.close_day(p_center uuid, p_work_date date, p_circle uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare d public.day_closures;
begin
  perform private.require_perm('work.close_day', p_center);
  if p_work_date is null or p_work_date > private.center_today(p_center) or p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date', 'reason')));
  end if;
  if p_circle is not null and not exists (select 1 from public.circles where id = p_circle and center_id = p_center) then
    perform private.raise_error('not_found');
  end if;
  begin
    insert into public.day_closures (center_id, circle_id, work_date, reason, closed_by)
    values (p_center, p_circle, p_work_date, btrim(p_reason), (select auth.uid())) returning * into d;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'day_already_closed'));
  end;
  return to_jsonb(d);
end
$$;

create function private.reopen_day(p_closure uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare d public.day_closures;
begin
  select * into d from public.day_closures where id = p_closure for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('work.close_day', d.center_id);
  if d.reopened_at is not null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'day_already_open')); end if;
  if p_reason is null or char_length(btrim(p_reason)) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  update public.day_closures set reopened_at = now(), reopened_by = (select auth.uid()), reopen_reason = btrim(p_reason)
  where id = d.id returning * into d;
  return to_jsonb(d);
end
$$;

-- ---------------------------------------------------------------- القراءة
-- شاشة الحلقة في يوم: للطاقم فقط (لا للطالب ولا ولي الأمر: هؤلاء يقرؤون تقدمهم عبر get_student_progress)
create function private.list_circle_day(p_circle uuid, p_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_date date;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  v_date := coalesce(p_date, private.center_today(c.center_id));
  return jsonb_build_object(
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id),
    'date', v_date,
    'scheduled', exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from v_date)::smallint
                         and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date)),
    'cancelled', exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = v_date),
    'closed', private.is_day_closed(c.center_id, c.id, v_date),
    'students', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'name', p.full_name,
        'progress', (select jsonb_build_object('current_juz', sp.current_juz, 'quarters_in_current_juz', sp.quarters_in_current_juz,
                       'juz_limit_quarters', sp.juz_limit_quarters, 'juz_completion_pending', sp.juz_completion_pending,
                       'total_new_quarters', sp.total_new_quarters) from public.student_progress sp where sp.student_id = s.id),
        'work', (select coalesce(jsonb_agg(to_jsonb(w) order by w.entered_at), '[]') from public.student_work w
                 where w.student_id = s.id and w.circle_id = c.id and w.work_date = v_date and w.voided_at is null),
        'open_assignments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'work_date', a.work_date, 'quarters', a.quarters, 'note', a.note) order by a.work_date), '[]')
                             from public.student_work a where a.student_id = s.id and a.kind = 'new_assignment' and a.voided_at is null
                             and not exists (select 1 from public.student_work f where f.fulfills_id = a.id and f.voided_at is null))
      ) order by p.full_name), '[]')
      from public.enrollments e
      join public.students s on s.id = e.student_id
      join public.profiles p on p.id = s.profile_id
      where e.circle_id = c.id and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)));
end
$$;

create function private.get_student_progress(p_student uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_center uuid; v_today date;
begin
  select home_center_id into v_center from public.students where id = p_student;
  if v_center is null then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  v_today := private.center_today(v_center);
  return jsonb_build_object(
    'progress', (select to_jsonb(sp) from public.student_progress sp where sp.student_id = p_student),
    'completions', (select coalesce(jsonb_agg(to_jsonb(c) order by c.juz), '[]') from public.student_juz_completions c where c.student_id = p_student),
    'last_7_days', (select jsonb_build_object(
        'new_quarters', coalesce(sum(quarters) filter (where kind = 'new_memorization'), 0),
        'review_quarters', coalesce(sum(quarters) filter (where kind = 'review'), 0))
      from public.student_work where student_id = p_student and voided_at is null and work_date > v_today - 7),
    'last_review_date', (select max(work_date) from public.student_work where student_id = p_student and kind = 'review' and voided_at is null),
    'open_assignments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'work_date', a.work_date, 'quarters', a.quarters, 'note', a.note) order by a.work_date), '[]')
      from public.student_work a where a.student_id = p_student and a.kind = 'new_assignment' and a.voided_at is null
        and not exists (select 1 from public.student_work f where f.fulfills_id = a.id and f.voided_at is null)));
end
$$;

-- ---------------------------------------------------------------- الأغلفة العامة (SECURITY INVOKER)
create function public.set_circle_schedule(p_circle uuid, p_weekdays int[], p_valid_from date default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.set_circle_schedule(p_circle, p_weekdays, p_valid_from) $$;
create function public.cancel_circle_day(p_circle uuid, p_work_date date, p_reason text)
returns jsonb language sql security invoker set search_path = '' as $$ select private.cancel_circle_day(p_circle, p_work_date, p_reason) $$;
create function public.restore_circle_day(p_circle uuid, p_work_date date)
returns void language sql security invoker set search_path = '' as $$ select private.restore_circle_day(p_circle, p_work_date) $$;
create function public.record_teacher_attendance(p_client_op_id uuid default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.record_teacher_attendance(p_client_op_id) $$;
create function public.correct_teacher_attendance(p_user uuid, p_center uuid, p_work_date date, p_status text, p_reason text, p_expected_version int default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.correct_teacher_attendance(p_user, p_center, p_work_date, p_status, p_reason, p_expected_version) $$;
create function public.list_teacher_attendance(p_user uuid, p_from date, p_to date)
returns jsonb language sql security invoker set search_path = '' as $$ select private.list_teacher_attendance(p_user, p_from, p_to) $$;
create function public.list_teacher_day()
returns jsonb language sql security invoker set search_path = '' as $$ select private.list_teacher_day() $$;
create function public.create_work(
  p_student uuid, p_circle uuid, p_kind text, p_quarters int, p_work_date date default null,
  p_start_idx int default null, p_end_idx int default null, p_note text default null, p_fulfills uuid default null,
  p_teacher uuid default null, p_client_op_id uuid default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.create_work(p_student, p_circle, p_work_date, p_kind, p_quarters, p_start_idx, p_end_idx, p_note, p_fulfills, p_teacher, p_client_op_id) $$;
create function public.update_work(
  p_work uuid, p_expected_version int, p_quarters int default null, p_start_idx int default null, p_end_idx int default null,
  p_clear_position boolean default false, p_note text default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.update_work(p_work, p_quarters, p_start_idx, p_end_idx, p_clear_position, p_note, p_expected_version) $$;
create function public.void_work(p_work uuid, p_reason text, p_expected_version int)
returns jsonb language sql security invoker set search_path = '' as $$ select private.void_work(p_work, p_reason, p_expected_version) $$;
create function public.confirm_juz_completion(p_student uuid, p_carry_quarters int default 0)
returns jsonb language sql security invoker set search_path = '' as $$ select private.confirm_juz_completion(p_student, p_carry_quarters) $$;
create function public.set_student_start_juz(p_student uuid, p_juz int)
returns jsonb language sql security invoker set search_path = '' as $$ select private.set_student_start_juz(p_student, p_juz) $$;
create function public.close_day(p_center uuid, p_work_date date, p_reason text, p_circle uuid default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.close_day(p_center, p_work_date, p_circle, p_reason) $$;
create function public.reopen_day(p_closure uuid, p_reason text)
returns jsonb language sql security invoker set search_path = '' as $$ select private.reopen_day(p_closure, p_reason) $$;
create function public.list_circle_day(p_circle uuid, p_work_date date default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.list_circle_day(p_circle, p_work_date) $$;
create function public.get_student_progress(p_student uuid)
returns jsonb language sql security invoker set search_path = '' as $$ select private.get_student_progress(p_student) $$;

-- ---------------------------------------------------------------- الامتيازات
revoke all on function
  private.validate_center_settings(jsonb), private.require_circle_perm(text, uuid), private.teacher_home_center(uuid),
  private.work_with_progress(public.student_work), private.authorize_work_change(public.student_work, text),
  private.create_work_core(uuid, uuid, date, text, int, int, int, text, uuid, uuid, uuid, uuid),
  private.set_circle_schedule(uuid, int[], date), private.cancel_circle_day(uuid, date, text), private.restore_circle_day(uuid, date),
  private.record_teacher_attendance(uuid), private.correct_teacher_attendance(uuid, uuid, date, text, text, int),
  private.list_teacher_attendance(uuid, date, date), private.list_teacher_day(),
  private.create_work(uuid, uuid, date, text, int, int, int, text, uuid, uuid, uuid),
  private.update_work(uuid, int, int, int, boolean, text, int), private.void_work(uuid, text, int),
  private.confirm_juz_completion(uuid, int), private.set_student_start_juz(uuid, int),
  private.close_day(uuid, date, uuid, text), private.reopen_day(uuid, text),
  private.list_circle_day(uuid, date), private.get_student_progress(uuid)
  from public, anon, authenticated;
grant execute on function
  private.set_circle_schedule(uuid, int[], date), private.cancel_circle_day(uuid, date, text), private.restore_circle_day(uuid, date),
  private.record_teacher_attendance(uuid), private.correct_teacher_attendance(uuid, uuid, date, text, text, int),
  private.list_teacher_attendance(uuid, date, date), private.list_teacher_day(),
  private.create_work(uuid, uuid, date, text, int, int, int, text, uuid, uuid, uuid),
  private.update_work(uuid, int, int, int, boolean, text, int), private.void_work(uuid, text, int),
  private.confirm_juz_completion(uuid, int), private.set_student_start_juz(uuid, int),
  private.close_day(uuid, date, uuid, text), private.reopen_day(uuid, text),
  private.list_circle_day(uuid, date), private.get_student_progress(uuid)
  to authenticated;

revoke all on function
  public.set_circle_schedule(uuid, int[], date), public.cancel_circle_day(uuid, date, text), public.restore_circle_day(uuid, date),
  public.record_teacher_attendance(uuid), public.correct_teacher_attendance(uuid, uuid, date, text, text, int),
  public.list_teacher_attendance(uuid, date, date), public.list_teacher_day(),
  public.create_work(uuid, uuid, text, int, date, int, int, text, uuid, uuid, uuid),
  public.update_work(uuid, int, int, int, int, boolean, text), public.void_work(uuid, text, int),
  public.confirm_juz_completion(uuid, int), public.set_student_start_juz(uuid, int),
  public.close_day(uuid, date, text, uuid), public.reopen_day(uuid, text),
  public.list_circle_day(uuid, date), public.get_student_progress(uuid)
  from public, anon, authenticated;
grant execute on function
  public.set_circle_schedule(uuid, int[], date), public.cancel_circle_day(uuid, date, text), public.restore_circle_day(uuid, date),
  public.record_teacher_attendance(uuid), public.correct_teacher_attendance(uuid, uuid, date, text, text, int),
  public.list_teacher_attendance(uuid, date, date), public.list_teacher_day(),
  public.create_work(uuid, uuid, text, int, date, int, int, text, uuid, uuid, uuid),
  public.update_work(uuid, int, int, int, int, boolean, text), public.void_work(uuid, text, int),
  public.confirm_juz_completion(uuid, int), public.set_student_start_juz(uuid, int),
  public.close_day(uuid, date, text, uuid), public.reopen_day(uuid, text),
  public.list_circle_day(uuid, date), public.get_student_progress(uuid)
  to authenticated;
