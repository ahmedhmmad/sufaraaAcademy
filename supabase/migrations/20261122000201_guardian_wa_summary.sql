-- D146 (spec/59، بطلب المالك واعتماده 2026-11-22): ملخص تقدم الطالب لولي أمره بواتساب بعد الحفظ بمدة،
-- رسالة واحدة لكل طالب في كل موعد (الحفظ الجديد قبل الموعد يؤجله، ورفع أيام عدة يصير رسالة بآخر يوم).

insert into public.app_settings (key, value) values
  ('guardian_wa', jsonb_build_object('enabled', true, 'delay_minutes', 30, 'batch_max', 40))
on conflict (key) do nothing;

create table public.guardian_wa_queue (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  work_date date not null,
  due_at timestamptz not null,
  status text not null default 'pending' check (status in ('pending', 'sending', 'sent', 'failed', 'cancelled')),
  requested_by uuid not null references public.profiles (id),
  phone text,
  batch text,
  attempts int not null default 0,
  claimed_at timestamptz,
  sent_at timestamptz,
  error text check (char_length(error) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- طالب واحد في الانتظار: هو ما يحقق الدمج
create unique index guardian_wa_queue_one_open on public.guardian_wa_queue (student_id) where status in ('pending', 'sending');
create index guardian_wa_queue_due on public.guardian_wa_queue (due_at) where status = 'pending';
create index guardian_wa_queue_student on public.guardian_wa_queue (student_id, created_at desc);
create trigger trg_audit after insert or update or delete on public.guardian_wa_queue for each row execute function private.audit_row();
alter table public.guardian_wa_queue enable row level security;
alter table public.guardian_wa_queue force row level security;
revoke all on public.guardian_wa_queue from anon, authenticated;

create function private.guardian_wa_settings() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'enabled', coalesce((s.value ->> 'enabled')::boolean, true),
    'delay_minutes', coalesce((s.value ->> 'delay_minutes')::int, 30),
    'batch_max', coalesce((s.value ->> 'batch_max')::int, 40))
  from (select (select value from public.app_settings where key = 'guardian_wa') as value) s
$$;

-- رقم الإرسال: رقم ولي الأمر في ملف الطالب، وإلا رقم واتساب الطالب
create function private.guardian_wa_phone(p_student uuid) returns text
language sql stable security definer set search_path = ''
as $$ select coalesce(d.guardian_phone, d.whatsapp) from public.student_details d where d.student_id = p_student $$;

-- سحب موافقة المراسلة: آخر موافقة messaging للطالب مسحوبة
create function private.guardian_wa_opted_out(p_student uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((select c.withdrawn_at is not null from public.consents c join public.students s on s.profile_id = c.subject_id
                   where s.id = p_student and c.type = 'messaging' order by c.given_at desc limit 1), false)
$$;

create function private.set_guardian_wa_settings(p_enabled boolean, p_delay_minutes int, p_batch_max int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  if p_enabled is null or p_delay_minutes not between 10 and 360 or p_batch_max not between 1 and 200 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('delay_minutes', 'batch_max')));
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('guardian_wa', jsonb_build_object('enabled', p_enabled, 'delay_minutes', p_delay_minutes, 'batch_max', p_batch_max), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return private.guardian_wa_settings();
end
$$;

-- إدراج الطالب في الانتظار بعد الحفظ (معلم الحلقة أو من يسجّل فيها)؛ الحفظ الجديد قبل الموعد يؤجله
create function private.queue_guardian_summary(p_student uuid, p_circle uuid, p_work_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  q public.guardian_wa_queue;
  v_set jsonb := private.guardian_wa_settings();
  v_due timestamptz;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  if not exists (select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle and e.status = 'active') then
    perform private.raise_error('not_found');
  end if;
  if not (v_set ->> 'enabled')::boolean then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'guardian_wa_disabled'));
  end if;
  if private.guardian_wa_phone(p_student) is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'guardian_wa_no_phone'));
  end if;
  if private.guardian_wa_opted_out(p_student) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'guardian_wa_opted_out'));
  end if;
  v_due := now() + make_interval(mins => (v_set ->> 'delay_minutes')::int);
  update public.guardian_wa_queue
     set due_at = v_due, work_date = greatest(work_date, coalesce(p_work_date, work_date)), circle_id = p_circle, center_id = c.center_id,
         requested_by = (select auth.uid()), updated_at = now()
   where student_id = p_student and status = 'pending'
  returning * into q;
  if not found then
    insert into public.guardian_wa_queue (student_id, circle_id, center_id, work_date, due_at, requested_by)
    values (p_student, p_circle, c.center_id, coalesce(p_work_date, private.center_today(c.center_id)), v_due, (select auth.uid()))
    returning * into q;
  end if;
  return jsonb_build_object('id', q.id, 'status', q.status, 'due_at', q.due_at, 'work_date', q.work_date);
end
$$;

-- حالة الملخص لطلاب الحلقة في لوحة التسجيل: هل للطالب رقم، وآخر ملخص له
create function private.guardian_wa_status(p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.require_circle_perm('recitation.write', p_circle);
  return jsonb_build_object('enabled', (private.guardian_wa_settings() ->> 'enabled')::boolean, 'students', coalesce((
    select jsonb_agg(jsonb_build_object(
      'student_id', e.student_id,
      'has_phone', private.guardian_wa_phone(e.student_id) is not null and not private.guardian_wa_opted_out(e.student_id),
      'status', l.status, 'due_at', l.due_at, 'sent_at', l.sent_at, 'work_date', l.work_date))
    from public.enrollments e
    left join lateral (select g.status, g.due_at, g.sent_at, g.work_date from public.guardian_wa_queue g
                        where g.student_id = e.student_id order by g.created_at desc limit 1) l on true
    where e.circle_id = p_circle and e.status = 'active'), '[]'::jsonb));
end
$$;

-- محتوى الملخص: حضور الطالب في يومه وأعماله غير الملغاة في الحلقة
create function private.guardian_wa_payload(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'id', q.id, 'student', pr.full_name, 'gender', pr.gender, 'circle', c.name, 'circle_type', c.type,
    'teacher', t.full_name, 'work_date', q.work_date,
    'attendance', (select a.status from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1),
    'attendance_note', (select a.note from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1),
    'work', coalesce((select jsonb_agg(jsonb_build_object('kind', w.kind, 'quarters', w.quarters, 'start_idx', w.start_idx, 'end_idx', w.end_idx, 'note', w.note,
                                                          'book', h.book_title) order by w.entered_at)
                      from public.student_work w left join public.hifz_programs h on h.code = w.program
                      where w.student_id = q.student_id and w.circle_id = q.circle_id and w.work_date = q.work_date
                        and w.voided_at is null and w.kind <> 'new_assignment'), '[]'::jsonb))
  from public.guardian_wa_queue q
  join public.students s on s.id = q.student_id
  join public.profiles pr on pr.id = s.profile_id
  join public.circles c on c.id = q.circle_id
  left join public.profiles t on t.id = q.requested_by
  where q.id = p_id
$$;

-- المرسِل (دور الخدمة وحده): يحجز ما حان موعده بحد أقصى للدورة، ويلغي ما لا شيء فيه يُرسل
create function private.guardian_wa_claim(p_batch text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_set jsonb := private.guardian_wa_settings();
  r record;
  v_payload jsonb;
  v_phone text;
  v_out jsonb := '[]'::jsonb;
begin
  if not (v_set ->> 'enabled')::boolean then return v_out; end if;
  -- ما بقي «قيد الإرسال» أكثر من 10 دقائق (توقّف المرسِل) يعود إلى الانتظار
  update public.guardian_wa_queue set status = 'pending', batch = null, updated_at = now()
   where status = 'sending' and claimed_at < now() - interval '10 minutes';
  for r in
    select q.id, q.student_id from public.guardian_wa_queue q
     where q.status = 'pending' and q.due_at <= now()
     order by q.due_at
     limit (v_set ->> 'batch_max')::int
     for update skip locked
  loop
    v_payload := private.guardian_wa_payload(r.id);
    v_phone := private.guardian_wa_phone(r.student_id);
    if private.guardian_wa_opted_out(r.student_id) then
      update public.guardian_wa_queue set status = 'cancelled', error = 'سحب ولي الأمر موافقة المراسلة', updated_at = now() where id = r.id;
    elsif v_phone is null then
      update public.guardian_wa_queue set status = 'failed', error = 'لا رقم واتساب', updated_at = now() where id = r.id;
    elsif coalesce(v_payload ->> 'attendance', '') in ('absent', 'excused')
          or (jsonb_array_length(v_payload -> 'work') = 0 and v_payload ->> 'attendance' is null) then
      -- غاب الطالب، أو لا عمل ولا حضور له (أُلغي قبل الموعد): لا رسالة
      update public.guardian_wa_queue set status = 'cancelled', updated_at = now() where id = r.id;
    else
      update public.guardian_wa_queue set status = 'sending', batch = p_batch, phone = v_phone, claimed_at = now(),
             attempts = attempts + 1, updated_at = now() where id = r.id;
      v_out := v_out || jsonb_build_array(v_payload || jsonb_build_object('phone', v_phone));
    end if;
  end loop;
  return v_out;
end
$$;

-- نتيجة الدفعة: المرفوض يفشل بسببه، وتعذّر الخدمة يعيد إلى الانتظار (حتى 3 محاولات)، والباقي أُرسل
create function private.guardian_wa_result(p_batch text, p_rejected jsonb, p_error text) returns int
language plpgsql security definer set search_path = ''
as $$
declare v_n int;
begin
  if p_error is not null then
    update public.guardian_wa_queue
       set status = case when attempts >= 3 then 'failed' else 'pending' end,
           due_at = now() + interval '5 minutes', error = left(p_error, 300), batch = null, updated_at = now()
     where batch = p_batch and status = 'sending';
    return 0;
  end if;
  update public.guardian_wa_queue q
     set status = 'failed', error = left(coalesce(x ->> 'reason', 'رُفضت الرسالة'), 300), updated_at = now()
    from jsonb_array_elements(coalesce(p_rejected, '[]'::jsonb)) x
   where q.batch = p_batch and q.status = 'sending' and q.id::text = x ->> 'externalId';
  update public.guardian_wa_queue set status = 'sent', sent_at = now(), error = null, updated_at = now()
   where batch = p_batch and status = 'sending';
  get diagnostics v_n = row_count;
  return v_n;
end
$$;

revoke all on function private.guardian_wa_settings(), private.guardian_wa_phone(uuid), private.guardian_wa_opted_out(uuid),
  private.set_guardian_wa_settings(boolean, int, int), private.queue_guardian_summary(uuid, uuid, date), private.guardian_wa_status(uuid),
  private.guardian_wa_payload(uuid), private.guardian_wa_claim(text), private.guardian_wa_result(text, jsonb, text) from public, anon, authenticated;
grant execute on function private.guardian_wa_settings(), private.set_guardian_wa_settings(boolean, int, int),
  private.queue_guardian_summary(uuid, uuid, date), private.guardian_wa_status(uuid) to authenticated;
grant execute on function private.guardian_wa_claim(text), private.guardian_wa_result(text, jsonb, text) to service_role;

create function public.guardian_wa_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.guardian_wa_settings() $$;
create function public.set_guardian_wa_settings(p_enabled boolean, p_delay_minutes int, p_batch_max int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_guardian_wa_settings(p_enabled, p_delay_minutes, p_batch_max) $$;
create function public.queue_guardian_summary(p_student uuid, p_circle uuid, p_work_date date default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.queue_guardian_summary(p_student, p_circle, p_work_date) $$;
create function public.guardian_wa_status(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.guardian_wa_status(p_circle) $$;
create function public.admin_guardian_wa_claim(p_batch text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.guardian_wa_claim(p_batch) $$;
create function public.admin_guardian_wa_result(p_batch text, p_rejected jsonb, p_error text) returns int
language sql security invoker set search_path = '' as $$ select private.guardian_wa_result(p_batch, p_rejected, p_error) $$;
revoke all on function public.guardian_wa_settings(), public.set_guardian_wa_settings(boolean, int, int), public.queue_guardian_summary(uuid, uuid, date),
  public.guardian_wa_status(uuid), public.admin_guardian_wa_claim(text), public.admin_guardian_wa_result(text, jsonb, text) from public, anon, authenticated;
grant execute on function public.guardian_wa_settings(), public.set_guardian_wa_settings(boolean, int, int), public.queue_guardian_summary(uuid, uuid, date),
  public.guardian_wa_status(uuid) to authenticated;
grant execute on function public.admin_guardian_wa_claim(text), public.admin_guardian_wa_result(text, jsonb, text) to service_role;
