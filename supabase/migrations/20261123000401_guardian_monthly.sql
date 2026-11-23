-- D157 (بطلب المالك 2026-11-23: «لم أرَ إمكانية إرسال حفظ الطالب اليومي والشهري لولي أمره عبر الواتساب»، واختار الإرسال من رقم الأكاديمية):
-- زر «إرسال لولي الأمر» في آخر بطاقة «إنجاز الطالب» يرسل ملخص الشهر (الجزء الحالي، والحفظ الكلي، وحفظ الشهر، والحضور عدداً، وخطة الشهر)
-- عبر مسار D146 نفسه: الطابور والمؤقّت وSendWhats. رسالة شهرية قائمة واحدة لكل طالب، مستقلة عن اليومية، وتُرسل مع أول دورة للمؤقّت.

alter table public.guardian_wa_queue add column kind text not null default 'daily' check (kind in ('daily', 'monthly'));
drop index public.guardian_wa_queue_one_open;
create unique index guardian_wa_queue_one_open on public.guardian_wa_queue (student_id, kind) where status in ('pending', 'sending');

-- اليومي كما هو، مقصوراً على نوعه
create or replace function private.queue_guardian_summary(p_student uuid, p_circle uuid, p_work_date date) returns jsonb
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
   where student_id = p_student and kind = 'daily' and status = 'pending'
  returning * into q;
  if not found then
    insert into public.guardian_wa_queue (student_id, circle_id, center_id, work_date, due_at, requested_by)
    values (p_student, p_circle, c.center_id, coalesce(p_work_date, private.center_today(c.center_id)), v_due, (select auth.uid()))
    returning * into q;
  end if;
  return jsonb_build_object('id', q.id, 'status', q.status, 'due_at', q.due_at, 'work_date', q.work_date);
end
$$;

create or replace function private.guardian_wa_status(p_circle uuid) returns jsonb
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
                        where g.student_id = e.student_id and g.kind = 'daily' order by g.created_at desc limit 1) l on true
    where e.circle_id = p_circle and e.status = 'active'), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- الشهري
-- حلقة الطالب التي يحق للمستخدم الرصد فيها (معلمها أو مشرفها)
create function private.guardian_monthly_circle(p_student uuid) returns uuid
language sql stable security definer set search_path = ''
as $$
  select e.circle_id from public.enrollments e
   where e.student_id = p_student and e.status = 'active' and private.has_circle_perm('recitation.write', e.circle_id)
   order by private.teaches_circle_for((select auth.uid()), e.circle_id) desc, e.start_date limit 1
$$;

create function private.queue_guardian_monthly(p_student uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_circle uuid := private.guardian_monthly_circle(p_student); c public.circles; q public.guardian_wa_queue;
begin
  if v_circle is null then perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.write')); end if;
  if not (private.guardian_wa_settings() ->> 'enabled')::boolean then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'guardian_wa_disabled'));
  end if;
  if private.guardian_wa_phone(p_student) is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'guardian_wa_no_phone'));
  end if;
  if private.guardian_wa_opted_out(p_student) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'guardian_wa_opted_out'));
  end if;
  select * into c from public.circles where id = v_circle;
  -- يُرسل مع أول دورة للمؤقّت، والضغط مرة ثانية قبلها لا يكرره
  update public.guardian_wa_queue set due_at = now(), circle_id = v_circle, center_id = c.center_id, work_date = private.center_today(c.center_id),
         requested_by = (select auth.uid()), updated_at = now()
   where student_id = p_student and kind = 'monthly' and status = 'pending'
  returning * into q;
  if not found then
    insert into public.guardian_wa_queue (student_id, circle_id, center_id, work_date, due_at, requested_by, kind)
    values (p_student, v_circle, c.center_id, private.center_today(c.center_id), now(), (select auth.uid()), 'monthly')
    returning * into q;
  end if;
  return jsonb_build_object('id', q.id, 'status', q.status, 'due_at', q.due_at);
end
$$;

-- حالة الزر في صفحة الطالب
create function private.guardian_monthly_status(p_student uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.guardian_monthly_circle(p_student) is not null then jsonb_build_object(
    'enabled', (private.guardian_wa_settings() ->> 'enabled')::boolean,
    'has_phone', private.guardian_wa_phone(p_student) is not null and not private.guardian_wa_opted_out(p_student),
    'last', (select jsonb_build_object('status', g.status, 'due_at', g.due_at, 'sent_at', g.sent_at, 'error', g.error)
               from public.guardian_wa_queue g where g.student_id = p_student and g.kind = 'monthly' order by g.created_at desc limit 1)) end
$$;

-- الحمولة: اليومي كما هو، والشهري بأرقام شهر يوم الطلب
create or replace function private.guardian_wa_payload(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'id', q.id, 'kind', q.kind, 'student', pr.full_name, 'gender', pr.gender, 'circle', c.name, 'circle_type', c.type,
    'teacher', t.full_name, 'work_date', q.work_date,
    'attendance', (select a.status from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1),
    'attendance_note', (select a.note from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1),
    'work', coalesce((select jsonb_agg(jsonb_build_object('kind', w.kind, 'quarters', w.quarters, 'start_idx', w.start_idx, 'end_idx', w.end_idx, 'note', w.note,
                                                          'book', h.book_title) order by w.entered_at)
                      from public.student_work w left join public.hifz_programs h on h.code = w.program
                      where w.student_id = q.student_id and w.circle_id = q.circle_id and w.work_date = q.work_date
                        and w.voided_at is null and w.kind <> 'new_assignment'), '[]'::jsonb))
    || case when q.kind = 'monthly' then jsonb_build_object('monthly', jsonb_build_object(
         'current_juz', sp.current_juz,
         'total_new_quarters', coalesce(sp.total_new_quarters, 0),
         'month_new_quarters', coalesce((select sum(w.quarters) from public.student_work w
                                          where w.student_id = q.student_id and w.kind = 'new_memorization' and w.voided_at is null
                                            and w.work_date >= date_trunc('month', q.work_date)::date and w.work_date <= q.work_date), 0),
         'attendance', (select jsonb_build_object('present', count(*) filter (where a.status = 'present'), 'late', count(*) filter (where a.status = 'late'),
                                                  'absent', count(*) filter (where a.status = 'absent'), 'excused', count(*) filter (where a.status = 'excused'))
                          from public.student_attendance a
                         where a.student_id = q.student_id and a.work_date >= date_trunc('month', q.work_date)::date and a.work_date <= q.work_date),
         'plan_kind', private.student_plan_kind(q.student_id),
         'plan_quarters', private.student_plan_for(q.student_id, q.work_date),
         'plan_done', private.student_plan_done(q.student_id, q.work_date)))
       else '{}'::jsonb end
  from public.guardian_wa_queue q
  join public.students s on s.id = q.student_id
  join public.profiles pr on pr.id = s.profile_id
  join public.circles c on c.id = q.circle_id
  left join public.profiles t on t.id = q.requested_by
  left join public.student_progress sp on sp.student_id = q.student_id
  where q.id = p_id
$$;

-- الحجز: اليومي يُلغى إن غاب الطالب أو لا عمل له، والشهري يُرسل كما هو
create or replace function private.guardian_wa_claim(p_batch text) returns jsonb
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
    select q.id, q.student_id, q.kind from public.guardian_wa_queue q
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
    elsif r.kind = 'daily' and (coalesce(v_payload ->> 'attendance', '') in ('absent', 'excused')
          or (jsonb_array_length(v_payload -> 'work') = 0 and v_payload ->> 'attendance' is null)) then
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

create function public.queue_guardian_monthly(p_student uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.queue_guardian_monthly(p_student) $$;
create function public.guardian_monthly_status(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.guardian_monthly_status(p_student) $$;
revoke all on function private.guardian_monthly_circle(uuid), private.queue_guardian_monthly(uuid), private.guardian_monthly_status(uuid),
  public.queue_guardian_monthly(uuid), public.guardian_monthly_status(uuid) from public, anon;
grant execute on function private.guardian_monthly_circle(uuid), private.queue_guardian_monthly(uuid), private.guardian_monthly_status(uuid),
  public.queue_guardian_monthly(uuid), public.guardian_monthly_status(uuid) to authenticated;
