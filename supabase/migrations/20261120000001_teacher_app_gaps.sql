-- تطبيق المعلم: سد فجوات الخادم في spec/50 §4 (D135)
--   ب: حضور الطلاب بمعرّف عملية (لا تكرار عند الإعادة) وبإصدار متوقَّع لكل طالب (كشف التعارض بدل «آخر كاتب يفوز»)
--   ج: حضور يوم سابق بنفس قاعدة الأعمال (D55، قرار ت-2): معلم الحلقة الذي أقرّ بحضوره ذلك اليوم ضمن نافذة المركز
--   د: تسجيل الجهاز ونبضته ورمز FCM (الإرسال من Admin API ينتظر مشروع Firebase)
--   هـ: قراءات بمؤشر للتطبيق: الاختبارات بانتظار الرصد، وسجل أعمال الطالب

-- ===== ب، ج: record_student_attendance =====
create unique index if not exists student_attendance_op on public.student_attendance (entered_by, client_op_id, student_id)
  where client_op_id is not null;
create index if not exists student_attendance_op_lookup on public.student_attendance (entered_by, client_op_id)
  where client_op_id is not null;

drop function public.record_student_attendance(uuid, jsonb, date);
drop function private.record_student_attendance(uuid, date, jsonb);

create function private.record_student_attendance(p_circle uuid, p_work_date date, p_items jsonb, p_client_op_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  v_today date;
  v_date date;
  it jsonb;
  v_student uuid;
  v_status text;
  v_base int;
  r public.student_attendance;
  v_out jsonb := '[]';
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('attendance.write', p_circle);
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items')));
  end if;

  -- إعادة إرسال نفس العملية: تُرجع ما سُجّل بها دون تطبيق جديد (M2)
  if p_client_op_id is not null and exists (
       select 1 from public.student_attendance a where a.entered_by = v_actor and a.client_op_id = p_client_op_id) then
    select coalesce(jsonb_agg(jsonb_build_object('student_id', a.student_id, 'status', a.status, 'version', a.version)), '[]'),
           min(a.work_date)
      into v_out, v_date
      from public.student_attendance a where a.entered_by = v_actor and a.client_op_id = p_client_op_id;
    return jsonb_build_object('circle_id', p_circle, 'work_date', v_date, 'count', jsonb_array_length(v_out),
                              'items', v_out, 'duplicate', true);
  end if;

  v_today := private.center_today(c.center_id);
  v_date := coalesce(p_work_date, v_today);
  if v_date > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date')));
  end if;
  -- يوم سابق: كقاعدة create_work (D54، D55، ت-2)
  if v_date < v_today
     and not (private.teaches_circle_for(v_actor, p_circle)
              and v_today - v_date <= private.teacher_backdate_days(c.center_id)
              and exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused'))) then
    perform private.require_perm('work.record_past_day', c.center_id);
  end if;
  if not exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = p_circle and sl.weekday = extract(isodow from v_date)::smallint
                 and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_scheduled'));
  end if;
  if exists (select 1 from public.circle_cancellations x where x.circle_id = p_circle and x.work_date = v_date) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_cancelled'));
  end if;
  if private.is_day_closed(c.center_id, p_circle, v_date) then
    perform private.require_perm('work.correct_closed_day', c.center_id);
  end if;
  -- المعلم الفاعل يُقرّ بحضوره أولاً؛ المشرف ومن يسجّل الأيام السابقة معفيان
  if private.teaches_circle_for(v_actor, p_circle)
     and not private.has_circle_perm('recitation.edit_any', p_circle)
     and not private.has_permission('work.record_past_day', c.center_id)
     and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_attendance_required'));
  end if;

  for it in select * from jsonb_array_elements(p_items) loop
    begin
      v_student := (it ->> 'student_id')::uuid;
      v_base := nullif(it ->> 'base_version', '')::int;
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('student_id')));
    end;
    v_status := it ->> 'status';
    if v_status is null or v_status not in ('present', 'absent', 'late', 'excused') then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('status')));
    end if;
    if not exists (select 1 from public.enrollments e where e.student_id = v_student and e.circle_id = p_circle
                   and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_not_enrolled_on_date'));
    end if;
    select * into r from public.student_attendance
      where student_id = v_student and circle_id = p_circle and work_date = v_date for update;
    if found then
      -- الإصدار المتوقَّع (اختياري): إن غيّر غيرُك الحالة بعد قراءتك يُرفض بدل الاستبدال الصامت
      if v_base is not null and v_base <> r.version then
        perform private.raise_error('stale_version', jsonb_build_object('student_id', v_student, 'version', r.version, 'status', r.status));
      end if;
      update public.student_attendance
        set status = v_status, note = nullif(btrim(it ->> 'note'), ''), entered_by = v_actor, entered_at = now(), client_op_id = p_client_op_id
        where id = r.id returning * into r;
    else
      insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, note, entered_by, client_op_id)
      values (v_student, p_circle, c.center_id, v_date, v_status, nullif(btrim(it ->> 'note'), ''), v_actor, p_client_op_id)
      returning * into r;
    end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('student_id', r.student_id, 'status', r.status, 'version', r.version));
  end loop;
  return jsonb_build_object('circle_id', p_circle, 'work_date', v_date, 'count', jsonb_array_length(v_out),
                            'items', v_out, 'duplicate', false);
end
$$;

create function public.record_student_attendance(p_circle uuid, p_items jsonb, p_work_date date default null, p_client_op_id uuid default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.record_student_attendance(p_circle, p_work_date, p_items, p_client_op_id) $$;

revoke all on function private.record_student_attendance(uuid, date, jsonb, uuid), public.record_student_attendance(uuid, jsonb, date, uuid)
  from public, anon, authenticated;
grant execute on function private.record_student_attendance(uuid, date, jsonb, uuid), public.record_student_attendance(uuid, jsonb, date, uuid)
  to authenticated;

-- list_circle_day: إصدار حضور كل طالب ليرسله التطبيق مع التعديل (base_version). الباقي كما في 20261119000003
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
                       'total_new_quarters', sp.total_new_quarters) from public.student_progress sp where sp.student_id = s.id),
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
$function$;

-- ===== د: الأجهزة =====
-- مفتاح الجهاز العام (Ed25519، 32 بايت) يولّده التطبيق لكل مستخدم على الجهاز (07 §1)، ويُسجَّل هنا.
create function private.register_device(p_platform text, p_app_version text, p_public_key text, p_fcm_token text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_key bytea;
  d public.devices;
begin
  if v_actor is null or not private.actor_ok(v_actor) then perform private.raise_error('unauthenticated'); end if;
  if p_platform is null or p_platform not in ('android', 'ios') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('platform')));
  end if;
  begin
    v_key := decode(p_public_key, 'base64');
  exception when others then
    v_key := null;
  end;
  if v_key is null or length(v_key) <> 32 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('public_key')));
  end if;
  if p_fcm_token is not null and char_length(p_fcm_token) > 4096 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('fcm_token')));
  end if;

  select * into d from public.devices where public_key = v_key for update;
  if found then
    if d.user_id <> v_actor then
      -- مفتاح مسجَّل لمستخدم آخر: لا يُنقل (كل مستخدم يولّد مفتاحه)
      perform private.raise_error('conflict', jsonb_build_object('reason', 'device_key_taken'));
    end if;
    if d.revoked_at is not null then
      perform private.raise_error('device_revoked');
    end if;
    update public.devices set platform = p_platform, app_version = left(p_app_version, 40),
      fcm_token = coalesce(nullif(btrim(p_fcm_token), ''), fcm_token), last_seen_at = now()
      where id = d.id returning * into d;
  else
    -- رمز FCM واحد لجهاز واحد: إن انتقل الرمز (مستخدم آخر على الهاتف نفسه) يُزال من السجل القديم
    if nullif(btrim(p_fcm_token), '') is not null then
      update public.devices set fcm_token = null where fcm_token = btrim(p_fcm_token);
    end if;
    insert into public.devices (user_id, platform, app_version, public_key, fcm_token, last_seen_at)
    values (v_actor, p_platform, left(p_app_version, 40), v_key, nullif(btrim(p_fcm_token), ''), now())
    returning * into d;
  end if;
  return jsonb_build_object('device_id', d.id, 'revoked', false);
end
$$;

create function private.device_heartbeat(p_device uuid, p_app_version text, p_pending_ops int, p_oldest_pending_at timestamptz, p_fcm_token text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  d public.devices;
begin
  if v_actor is null or not private.actor_ok(v_actor) then perform private.raise_error('unauthenticated'); end if;
  select * into d from public.devices where id = p_device and user_id = v_actor for update;
  if not found then perform private.raise_error('not_found'); end if;
  if d.revoked_at is not null then
    -- الجهاز ملغى: يُبلَّغ التطبيق ليدفع ما يمكن ثم يمحو (07 §6)
    return jsonb_build_object('device_id', d.id, 'revoked', true, 'reason', d.revoke_reason);
  end if;
  if p_pending_ops is not null and p_pending_ops not between 0 and 100000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('pending_ops')));
  end if;
  if nullif(btrim(p_fcm_token), '') is not null and d.fcm_token is distinct from btrim(p_fcm_token) then
    update public.devices set fcm_token = null where fcm_token = btrim(p_fcm_token) and id <> d.id;
  end if;
  update public.devices set
    last_seen_at = now(),
    app_version = coalesce(left(p_app_version, 40), app_version),
    pending_ops_reported = coalesce(p_pending_ops, 0),
    oldest_pending_at = case when coalesce(p_pending_ops, 0) = 0 then null else p_oldest_pending_at end,
    fcm_token = coalesce(nullif(btrim(p_fcm_token), ''), fcm_token)
  where id = d.id;
  return jsonb_build_object('device_id', d.id, 'revoked', false);
end
$$;

-- الخروج: يُزال رمز FCM حتى لا تصل إشعارات المستخدم إلى جهاز خرج منه (08: التوكنات تُحذف عند الخروج)
create function private.unregister_push(p_device uuid) returns void
language sql security definer set search_path = ''
as $$
  update public.devices set fcm_token = null where id = p_device and user_id = (select auth.uid());
$$;

create function public.register_device(p_platform text, p_app_version text, p_public_key text, p_fcm_token text default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.register_device(p_platform, p_app_version, p_public_key, p_fcm_token) $$;
create function public.device_heartbeat(p_device uuid, p_app_version text default null, p_pending_ops int default 0,
                                        p_oldest_pending_at timestamptz default null, p_fcm_token text default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.device_heartbeat(p_device, p_app_version, p_pending_ops, p_oldest_pending_at, p_fcm_token) $$;
create function public.unregister_push(p_device uuid) returns void language sql security invoker set search_path = ''
as $$ select private.unregister_push(p_device) $$;

-- ===== هـ: قراءات بمؤشر =====
-- الاختبارات بانتظار رصدي (حالة «الرصد»): للمُختبِر المعيَّن ولمن يملك exams.score في المركز. المؤشر: (الموعد، المعرّف)
create function private.my_exams_to_score(p_limit int, p_cursor text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 100);
  v_at timestamptz;
  v_id uuid;
  v_rows jsonb;
  v_n int;
begin
  if v_actor is null or not private.actor_ok(v_actor) then perform private.raise_error('unauthenticated'); end if;
  if p_cursor is not null then
    begin
      v_at := split_part(p_cursor, '|', 1)::timestamptz;
      v_id := split_part(p_cursor, '|', 2)::uuid;
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('cursor')));
    end;
  end if;
  with x as (
    select e.*, coalesce(e.scheduled_at, e.created_at) as k
      from public.exams e
     where e.status = 'scoring'
       and (e.examiner_id = v_actor or private.has_permission('exams.score', e.center_id, private.exam_qualifier(e.kind)))
       and (p_cursor is null or (coalesce(e.scheduled_at, e.created_at), e.id) > (v_at, v_id))
     order by coalesce(e.scheduled_at, e.created_at), e.id
     limit v_limit + 1)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'title', x.title, 'kind', x.kind, 'status', x.status, 'scheduled_at', x.scheduled_at,
           'circle', (select jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type) from public.circles c where c.id = x.circle_id),
           'candidates', (select count(*) from public.exam_candidates ec where ec.exam_id = x.id),
           'scored', (select count(*) from public.exam_results r where r.exam_id = x.id),
           'cursor', to_char(x.k at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') || '|' || x.id) order by x.k, x.id), '[]'),
         count(*)
    into v_rows, v_n from x;
  if v_n > v_limit then
    v_rows := v_rows - v_limit;
    return jsonb_build_object('items', v_rows, 'next_cursor', v_rows -> (v_limit - 1) ->> 'cursor');
  end if;
  return jsonb_build_object('items', v_rows, 'next_cursor', null);
end
$$;

-- سجل أعمال الطالب (الأحدث أولاً) لشاشة «تقدم الطالب». المؤشر: (التاريخ، وقت الإدخال، المعرّف)
create function private.list_student_work(p_student uuid, p_limit int, p_cursor text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 30), 1), 100);
  v_date date;
  v_at timestamptz;
  v_id uuid;
  v_rows jsonb;
  v_n int;
begin
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  if p_cursor is not null then
    begin
      v_date := split_part(p_cursor, '|', 1)::date;
      v_at := split_part(p_cursor, '|', 2)::timestamptz;
      v_id := split_part(p_cursor, '|', 3)::uuid;
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('cursor')));
    end;
  end if;
  with x as (
    select w.* from public.student_work w
     where w.student_id = p_student and w.voided_at is null
       and (p_cursor is null or (w.work_date, w.entered_at, w.id) < (v_date, v_at, v_id))
     order by w.work_date desc, w.entered_at desc, w.id desc
     limit v_limit + 1)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'work_date', x.work_date, 'kind', x.kind, 'quarters', x.quarters, 'start_idx', x.start_idx, 'end_idx', x.end_idx,
           'note', x.note, 'program', x.program, 'circle_id', x.circle_id,
           'cursor', x.work_date || '|' || to_char(x.entered_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') || '|' || x.id)
           order by x.work_date desc, x.entered_at desc, x.id desc), '[]'),
         count(*)
    into v_rows, v_n from x;
  if v_n > v_limit then
    v_rows := v_rows - v_limit;
    return jsonb_build_object('items', v_rows, 'next_cursor', v_rows -> (v_limit - 1) ->> 'cursor');
  end if;
  return jsonb_build_object('items', v_rows, 'next_cursor', null);
end
$$;

create function public.my_exams_to_score(p_limit int default 20, p_cursor text default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_exams_to_score(p_limit, p_cursor) $$;
create function public.list_student_work(p_student uuid, p_limit int default 30, p_cursor text default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_student_work(p_student, p_limit, p_cursor) $$;

revoke all on function
  private.register_device(text, text, text, text), private.device_heartbeat(uuid, text, int, timestamptz, text), private.unregister_push(uuid),
  private.my_exams_to_score(int, text), private.list_student_work(uuid, int, text),
  public.register_device(text, text, text, text), public.device_heartbeat(uuid, text, int, timestamptz, text), public.unregister_push(uuid),
  public.my_exams_to_score(int, text), public.list_student_work(uuid, int, text)
  from public, anon, authenticated;
grant execute on function
  private.register_device(text, text, text, text), private.device_heartbeat(uuid, text, int, timestamptz, text), private.unregister_push(uuid),
  private.my_exams_to_score(int, text), private.list_student_work(uuid, int, text),
  public.register_device(text, text, text, text), public.device_heartbeat(uuid, text, int, timestamptz, text), public.unregister_push(uuid),
  public.my_exams_to_score(int, text), public.list_student_work(uuid, int, text)
  to authenticated;
