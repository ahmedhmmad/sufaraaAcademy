-- F2: تطبيق المعلم دون اتصال (spec/53، D138، D140؛ والبروتوكول spec/07 v0.2).
-- الطابور على الجهاز يُرسل عبر /api/v1/sync/push (يتحقق من توقيع الجهاز) إلى apply_sync_ops، التي تستدعي
-- **الدوال الحالية نفسها** لكل عملية داخل savepoint، وتحفظ النتيجة بمعرّف العملية (لا تكرار)، والمرفوض يذهب
-- إلى sync_rejections ليراه المشرف ويعيد تقديمه باسمه (D11، BR-2.14). ولا منطق عمل جديد هنا.

-- ===== نافذة الأيام السابقة للعمليات المعلّقة (ف-3) =====
-- مرساة الجهاز: وقت آخر لقطة نزّلها. العملية المعلّقة يُقبل تاريخها إن لم يسبق «المرساة − نافذة المركز»،
-- فانقطاع أطول من النافذة لا يُفقد أيامه الأولى، بحد أقصى 14 يوماً إضافية (D25).
alter table public.devices add column sync_anchor_at timestamptz;

-- الدوال الحالية تقرأ النافذة من هنا؛ apply_sync_ops وحدها تضبط الإضافة داخل معاملتها (set_config محلي)،
-- ولا يستطيع العميل ضبطها (set_config غير معرَّضة في الـ API).
create or replace function private.teacher_backdate_days(p_center uuid) returns int
language sql stable security definer set search_path = ''
as $$
  select coalesce((select (settings ->> 'sync_backdate_days')::int from public.centers where id = p_center), 7)
       + greatest(0, least(14, coalesce(nullif(current_setting('sufraa.sync_extra_days', true), '')::int, 0)))
$$;

-- ===== السجلات =====
-- نتيجة كل عملية وصلت (مطبَّقة أو مرفوضة): الإعادة بنفس المعرّف ترجعها دون تنفيذ ثانٍ (07 §2، S1)
create table private.sync_ops (
  op_id uuid primary key,
  user_id uuid not null references public.profiles (id),
  device_id uuid references public.devices (id),
  op_type text not null,
  status text not null check (status in ('applied', 'conflict', 'rejected', 'invalid')),
  result jsonb,
  received_at timestamptz not null default now()
);
create index sync_ops_user_idx on private.sync_ops (user_id, received_at desc);

-- المرفوضات: يراها المرسل، ومن له sync.review في مركز السجل، عبر الدوال أدناه فقط
create table public.sync_rejections (
  id uuid primary key default gen_random_uuid(),
  op_id uuid not null unique,
  user_id uuid not null references public.profiles (id),
  device_id uuid references public.devices (id),
  center_id uuid references public.centers (id),
  circle_id uuid references public.circles (id),
  op_type text not null,
  payload jsonb not null,
  work_date date,
  error_code text not null,
  error_details jsonb not null default '{}',
  created_at timestamptz not null default now(),
  status text not null default 'open' check (status in ('open', 'resubmitted', 'dismissed')),
  handled_by uuid references public.profiles (id),
  handled_at timestamptz,
  handled_note text check (char_length(handled_note) <= 500),
  resubmit_result jsonb,
  version int not null default 1
);
create index sync_rejections_center_idx on public.sync_rejections (center_id, status, created_at desc);
create index sync_rejections_user_idx on public.sync_rejections (user_id, created_at desc);
alter table public.sync_rejections enable row level security;
alter table public.sync_rejections force row level security;
-- لا سياسات: لا قراءة ولا كتابة مباشرة؛ الوصول عبر list_sync_rejections وresubmit/dismiss
revoke all on public.sync_rejections from public, anon, authenticated;

-- ===== التوزيع على الدوال الحالية =====
create function private.sync_dispatch(p_type text, p jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  case p_type
    when 'teacher_attendance.record' then
      return private.record_teacher_attendance((p ->> 'p_client_op_id')::uuid, (p ->> 'p_work_date')::date);
    when 'student_attendance.record' then
      return private.record_student_attendance((p ->> 'p_circle')::uuid, (p ->> 'p_work_date')::date, p -> 'p_items',
                                               (p ->> 'p_client_op_id')::uuid);
    when 'work.create' then
      return private.create_work((p ->> 'p_student')::uuid, (p ->> 'p_circle')::uuid, (p ->> 'p_work_date')::date, p ->> 'p_kind',
                                 (p ->> 'p_quarters')::numeric, (p ->> 'p_start_idx')::int, (p ->> 'p_end_idx')::int, p ->> 'p_note',
                                 (p ->> 'p_fulfills')::uuid, null, (p ->> 'p_client_op_id')::uuid);
    when 'work.update' then
      return private.update_work((p ->> 'p_work')::uuid, (p ->> 'p_quarters')::numeric, (p ->> 'p_start_idx')::int, (p ->> 'p_end_idx')::int,
                                 coalesce((p ->> 'p_clear_position')::boolean, false), p ->> 'p_note', (p ->> 'p_expected_version')::int);
    when 'work.void' then
      return private.void_work((p ->> 'p_work')::uuid, p ->> 'p_reason', (p ->> 'p_expected_version')::int);
    when 'exam_scores.submit' then
      return to_jsonb(private.submit_exam_scores((p ->> 'p_exam')::uuid, p -> 'p_items'));
    else
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('op_type')));
  end case;
end
$$;

create function private.sync_try_json(p text) returns jsonb
language plpgsql immutable set search_path = ''
as $$
begin
  return coalesce(nullif(p, '')::jsonb, '{}');
exception when others then
  return '{}';
end
$$;

-- مركز العملية وحلقتها وتاريخها: لتوجيه المرفوض إلى مشرف مركزه
create function private.sync_op_scope(p_type text, p jsonb, out center_id uuid, out circle_id uuid, out work_date date)
language plpgsql stable security definer set search_path = ''
as $$
begin
  begin
    if p_type in ('student_attendance.record', 'work.create') then
      circle_id := (p ->> 'p_circle')::uuid;
      work_date := (p ->> 'p_work_date')::date;
    elsif p_type in ('work.update', 'work.void') then
      select w.circle_id, w.work_date into circle_id, work_date from public.student_work w where w.id = (p ->> 'p_work')::uuid;
    elsif p_type = 'exam_scores.submit' then
      select e.circle_id, e.center_id into circle_id, center_id from public.exams e where e.id = (p ->> 'p_exam')::uuid;
    elsif p_type = 'teacher_attendance.record' then
      work_date := (p ->> 'p_work_date')::date;
      center_id := private.teacher_home_center((select auth.uid()));
    end if;
  exception when others then
    null;  -- حمولة تالفة: يبقى النطاق فارغاً
  end;
  if center_id is null and circle_id is not null then
    select c.center_id into center_id from public.circles c where c.id = circle_id;
  end if;
end
$$;

-- p_ops: [{op_id, op_type, payload}] بالترتيب. الرد لكل عملية: applied | duplicate | conflict | rejected | invalid | retry_later | skipped.
-- أول retry_later يوقف الدفعة (skipped للباقي) حفاظاً على الترتيب (07 §2).
create function private.apply_sync_ops(p_device uuid, p_ops jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  d public.devices;
  v_extra int;
  op jsonb;
  v_id uuid;
  v_type text;
  v_payload jsonb;
  v_res jsonb;
  v_status text;
  v_code text;
  v_details jsonb;
  v_state text;
  v_prev private.sync_ops;
  v_out jsonb := '[]';
  v_stop boolean := false;
  v_rej uuid;
  sc record;
begin
  if v_actor is null or not private.actor_ok(v_actor) then perform private.raise_error('unauthenticated'); end if;
  select * into d from public.devices where id = p_device and user_id = v_actor;
  if not found then perform private.raise_error('not_found'); end if;
  if d.revoked_at is not null then perform private.raise_error('device_revoked'); end if;
  if p_ops is null or jsonb_typeof(p_ops) <> 'array' or jsonb_array_length(p_ops) > 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('ops'), 'max', 100));
  end if;

  v_extra := greatest(0, least(14, ceil(extract(epoch from now() - coalesce(d.sync_anchor_at, now())) / 86400)::int));
  perform set_config('sufraa.sync_extra_days', v_extra::text, true);

  for op in select * from jsonb_array_elements(p_ops) loop
    v_res := null; v_code := null; v_details := null; v_rej := null;
    begin
      v_id := (op ->> 'op_id')::uuid;
    exception when others then
      v_id := null;
    end;
    v_type := op ->> 'op_type';
    v_payload := coalesce(op -> 'payload', '{}');
    if v_stop then
      v_out := v_out || jsonb_build_array(jsonb_build_object('op_id', op ->> 'op_id', 'status', 'skipped'));
      continue;
    end if;
    if v_id is null or v_type is null then
      v_out := v_out || jsonb_build_array(jsonb_build_object('op_id', op ->> 'op_id', 'status', 'invalid',
                                                              'error', jsonb_build_object('code', 'validation_failed')));
      continue;
    end if;

    select * into v_prev from private.sync_ops where op_id = v_id;
    if found then
      if v_prev.user_id <> v_actor then
        v_out := v_out || jsonb_build_array(jsonb_build_object('op_id', v_id, 'status', 'invalid',
                                                                'error', jsonb_build_object('code', 'conflict', 'details', jsonb_build_object('reason', 'op_id_taken'))));
      else
        v_out := v_out || jsonb_build_array(jsonb_build_object('op_id', v_id, 'status', 'duplicate', 'original_status', v_prev.status)
                                            || coalesce(v_prev.result, '{}'));
      end if;
      continue;
    end if;

    begin
      v_res := private.sync_dispatch(v_type, v_payload);
      v_status := 'applied';
    exception
      when sqlstate 'P0001' then
        v_code := sqlerrm;
        get stacked diagnostics v_state = pg_exception_detail;
        v_details := private.sync_try_json(v_state);
        v_status := case
          when v_code in ('stale_version', 'conflict') then 'conflict'
          when v_code = 'validation_failed' and coalesce(v_details -> 'fields', '[]') ? 'work_date' then 'rejected'
          when v_code = 'validation_failed' then 'invalid'
          else 'rejected' end;
      when sqlstate '22000' or sqlstate '22P02' or sqlstate '22007' or sqlstate '22008' or sqlstate '22003' or sqlstate '23502' then
        v_code := 'validation_failed';
        v_details := jsonb_build_object('reason', 'malformed_payload');
        v_status := 'invalid';
      when others then
        v_status := 'retry_later';
        v_code := 'internal';
    end;

    if v_status = 'retry_later' then
      v_stop := true;
      v_out := v_out || jsonb_build_array(jsonb_build_object('op_id', v_id, 'status', 'retry_later'));
      continue;
    end if;

    if v_status = 'rejected' then
      select * into sc from private.sync_op_scope(v_type, v_payload);
      insert into public.sync_rejections (op_id, user_id, device_id, center_id, circle_id, op_type, payload, work_date, error_code, error_details)
      values (v_id, v_actor, p_device, sc.center_id, sc.circle_id, v_type, v_payload, sc.work_date, v_code, v_details)
      returning id into v_rej;
    end if;

    insert into private.sync_ops (op_id, user_id, device_id, op_type, status, result)
    values (v_id, v_actor, p_device, v_type, v_status,
            case when v_status = 'applied' then jsonb_build_object('row', v_res)
                 else jsonb_build_object('error', jsonb_build_object('code', v_code, 'details', v_details), 'rejection_id', v_rej) end);

    v_out := v_out || jsonb_build_array(
      jsonb_build_object('op_id', v_id, 'status', v_status)
      || case when v_status = 'applied' then jsonb_build_object('row', v_res)
              else jsonb_build_object('error', jsonb_build_object('code', v_code, 'details', v_details), 'rejection_id', v_rej) end);
  end loop;

  perform set_config('sufraa.sync_extra_days', '0', true);
  update public.devices set last_seen_at = now() where id = p_device;
  return jsonb_build_object('server_time', now(), 'results', v_out);
end
$$;

-- ===== لقطة القراءة (ف-2) =====
-- كل ما يلزم لبناء «يومي» و«الحلقة اليوم» و«رصد الطالب» ورصد الاختبار على الجهاز لأي يوم في النافذة
-- (21 يوماً سابقة لبيانات الأيام، و14 يوماً قادمة للإلغاءات والإغلاقات). تُستبدل كاملة عند كل اتصال، وتضبط مرساة الجهاز.
create function private.teacher_offline_snapshot(p_device uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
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
                           'total_new_quarters', sp.total_new_quarters) from public.student_progress sp where sp.student_id = s.id),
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
$$;

-- ===== المرفوضات (D11، BR-2.14) =====
create function private.list_sync_rejections(p_status text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
begin
  if v_actor is null or not private.actor_ok(v_actor) then perform private.raise_error('unauthenticated'); end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', r.id, 'op_id', r.op_id, 'op_type', r.op_type, 'payload', r.payload, 'work_date', r.work_date,
      'error_code', r.error_code, 'error_details', r.error_details, 'created_at', r.created_at, 'status', r.status,
      'handled_at', r.handled_at, 'handled_note', r.handled_note, 'resubmit_result', r.resubmit_result, 'version', r.version,
      'sender', (select jsonb_build_object('id', p.id, 'name', p.full_name) from public.profiles p where p.id = r.user_id),
      'handler', (select p.full_name from public.profiles p where p.id = r.handled_by),
      'center', (select jsonb_build_object('id', ce.id, 'name', ce.name) from public.centers ce where ce.id = r.center_id),
      'circle', (select jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type) from public.circles c where c.id = r.circle_id),
      'can_review', r.center_id is not null and private.has_permission('sync.review', r.center_id)
    ) order by r.created_at desc), '[]')
    from (select * from public.sync_rejections r0
          where (p_status is null or r0.status = p_status)
            and (r0.user_id = v_actor or (r0.center_id is not null and private.has_permission('sync.review', r0.center_id)))
          order by r0.created_at desc limit 500) r);
end
$$;

-- إعادة التقديم: عمل جديد باسم المُعيد وبصلاحياته الآن (لا نافذة إضافية)، بمعرّف عملية جديد، مرة واحدة.
-- المرسل الأصلي يبقى في سجل المرفوض (observed_by في BR-2.14)، والنتيجة تُحفظ فيه.
create function private.resubmit_sync_rejection(p_id uuid, p_payload jsonb, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  r public.sync_rejections;
  v_payload jsonb;
  v_res jsonb;
begin
  select * into r from public.sync_rejections where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.center_id is null or not private.has_permission('sync.review', r.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'sync.review'));
  end if;
  perform private.check_version(p_expected_version, r.version);
  if r.status <> 'open' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rejection_already_handled')); end if;
  -- إقرار المعلم بحضوره شخصي: لا يُعاد باسم غيره، ويُصحَّح من «حضور المعلمين» (correct_teacher_attendance) ثم يُغلق هنا
  if r.op_type = 'teacher_attendance.record' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_resubmittable'));
  end if;
  v_payload := coalesce(p_payload, r.payload);
  -- معرّف عملية جديد للإدخال الجديد، وبلا إصدارات الجهاز القديمة: المُعيد يقرّر على الحالة الحالية
  if v_payload ? 'p_client_op_id' then v_payload := jsonb_set(v_payload, '{p_client_op_id}', to_jsonb(gen_random_uuid())); end if;
  if r.op_type = 'student_attendance.record' then
    v_payload := jsonb_set(v_payload, '{p_items}', (select coalesce(jsonb_agg(i - 'base_version'), '[]') from jsonb_array_elements(v_payload -> 'p_items') i));
  elsif r.op_type = 'exam_scores.submit' then
    v_payload := jsonb_set(v_payload, '{p_items}', (select coalesce(jsonb_agg((i - 'base_version') || jsonb_build_object('client_op_id', gen_random_uuid())), '[]')
                                                     from jsonb_array_elements(v_payload -> 'p_items') i));
  end if;
  perform set_config('sufraa.sync_extra_days', '0', true);
  v_res := private.sync_dispatch(r.op_type, v_payload);
  update public.sync_rejections
     set status = 'resubmitted', handled_by = v_actor, handled_at = now(), resubmit_result = v_res, version = version + 1
   where id = r.id;
  return jsonb_build_object('id', r.id, 'status', 'resubmitted', 'result', v_res);
end
$$;

create function private.dismiss_sync_rejection(p_id uuid, p_note text, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  r public.sync_rejections;
begin
  select * into r from public.sync_rejections where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.center_id is null or not private.has_permission('sync.review', r.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'sync.review'));
  end if;
  perform private.check_version(p_expected_version, r.version);
  if r.status <> 'open' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'rejection_already_handled')); end if;
  if p_note is null or char_length(btrim(p_note)) = 0 or char_length(p_note) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note')));
  end if;
  update public.sync_rejections
     set status = 'dismissed', handled_by = v_actor, handled_at = now(), handled_note = btrim(p_note), version = version + 1
   where id = r.id;
  return jsonb_build_object('id', r.id, 'status', 'dismissed');
end
$$;

-- ===== الواجهات العامة =====
create function public.apply_sync_ops(p_device uuid, p_ops jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.apply_sync_ops(p_device, p_ops) $$;
create function public.teacher_offline_snapshot(p_device uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.teacher_offline_snapshot(p_device) $$;
create function public.list_sync_rejections(p_status text default 'open') returns jsonb
language sql security invoker set search_path = '' as $$ select private.list_sync_rejections(p_status) $$;
create function public.resubmit_sync_rejection(p_id uuid, p_expected_version int, p_payload jsonb default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.resubmit_sync_rejection(p_id, p_payload, p_expected_version) $$;
create function public.dismiss_sync_rejection(p_id uuid, p_note text, p_expected_version int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.dismiss_sync_rejection(p_id, p_note, p_expected_version) $$;

revoke all on function
  private.sync_dispatch(text, jsonb), private.sync_op_scope(text, jsonb), private.sync_try_json(text), private.apply_sync_ops(uuid, jsonb),
  private.teacher_offline_snapshot(uuid), private.list_sync_rejections(text),
  private.resubmit_sync_rejection(uuid, jsonb, int), private.dismiss_sync_rejection(uuid, text, int),
  public.apply_sync_ops(uuid, jsonb), public.teacher_offline_snapshot(uuid), public.list_sync_rejections(text),
  public.resubmit_sync_rejection(uuid, int, jsonb), public.dismiss_sync_rejection(uuid, text, int)
  from public, anon, authenticated;
grant execute on function
  private.apply_sync_ops(uuid, jsonb), private.teacher_offline_snapshot(uuid), private.list_sync_rejections(text),
  private.resubmit_sync_rejection(uuid, jsonb, int), private.dismiss_sync_rejection(uuid, text, int),
  public.apply_sync_ops(uuid, jsonb), public.teacher_offline_snapshot(uuid), public.list_sync_rejections(text),
  public.resubmit_sync_rejection(uuid, int, jsonb), public.dismiss_sync_rejection(uuid, text, int)
  to authenticated;
