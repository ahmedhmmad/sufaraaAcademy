-- D243 / spec/100 المرحلة أ: حالة التسجيل لكل تسجيل (مسجّل، متوقف، منقطع) منفصلة عن الحضور اليومي.
-- متوقف: إجازة مؤقتة أقل من شهر (بتاريخ عودة إلزامي) أو دوام متقطّع. منقطع: غياب شهر كامل فأكثر.
-- التغيير لا يحتاج موافقة: المعلم لحلقته والمشرف ومدير المركز يغيّرونها، ويُبلَّغ مشرفو المركز ومديره بكل تغيير.

-- ---------------------------------------------------------------- الأعمدة
alter table public.enrollments
  add column attendance_state text not null default 'regular'
    check (attendance_state in ('regular', 'paused', 'lapsed')),
  add column pause_reason text check (pause_reason in ('temporary', 'intermittent')),
  add column expected_return date,
  add column state_since date,
  add column state_manual_at timestamptz,
  add constraint enrollments_state_pause_chk check (
    (attendance_state = 'paused') = (pause_reason is not null)
    and (expected_return is null or pause_reason = 'temporary')
    and (pause_reason is distinct from 'temporary' or expected_return is not null));

-- ---------------------------------------------------------------- السجل
create table public.enrollment_state_log (
  id bigint generated always as identity primary key,
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  from_state text not null,
  to_state text not null,
  pause_reason text,
  expected_return date,
  source text not null check (source in ('manual', 'auto', 'attendance', 'monthly_end')),
  reason text check (char_length(reason) <= 500),
  indicator jsonb,
  changed_by uuid,
  changed_at timestamptz not null default now()
);
create index enrollment_state_log_enrollment_idx on public.enrollment_state_log (enrollment_id, changed_at);
create index enrollment_state_log_center_idx on public.enrollment_state_log (center_id, changed_at);
alter table public.enrollment_state_log enable row level security;
alter table public.enrollment_state_log force row level security;
create policy enrollment_state_log_select on public.enrollment_state_log for select to authenticated
  using (private.has_student_perm('students.read', student_id));
revoke all on public.enrollment_state_log from public, anon, authenticated;
grant select on public.enrollment_state_log to authenticated;

-- ---------------------------------------------------------------- التطبيق (داخلي: للتغيير اليدوي والكشف التلقائي)
create function private.state_label(p_state text, p_pause text) returns text
language sql immutable set search_path = ''
as $$
  select case p_state when 'regular' then 'مسجّل'
                      when 'lapsed' then 'منقطع'
                      else case p_pause when 'temporary' then 'متوقف (إجازة)' else 'متوقف (متقطّع)' end end
$$;

create function private.apply_enrollment_state(
  p_enrollment uuid, p_state text, p_pause_reason text, p_expected_return date,
  p_source text, p_reason text, p_indicator jsonb
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  e public.enrollments;
  v_student text;
  v_circle text;
  v_type text;
  v_today date;
  v_title text;
  v_body text;
  v_user uuid;
begin
  select * into e from public.enrollments where id = p_enrollment for update;
  if not found or e.status <> 'active' then perform private.raise_error('not_found'); end if;
  if p_state = 'paused' then
    if p_pause_reason is null then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('pause_reason')));
    end if;
  else
    p_pause_reason := null;
  end if;
  if p_pause_reason is distinct from 'temporary' then p_expected_return := null; end if;
  if e.attendance_state = p_state and e.pause_reason is not distinct from p_pause_reason
     and e.expected_return is not distinct from p_expected_return then
    return false;
  end if;

  v_today := private.center_today(e.center_id);
  update public.enrollments
     set attendance_state = p_state, pause_reason = p_pause_reason, expected_return = p_expected_return,
         state_since = v_today,
         state_manual_at = case when p_source = 'manual' then now() else state_manual_at end
   where id = e.id;

  insert into public.enrollment_state_log (enrollment_id, student_id, circle_id, center_id, from_state, to_state,
                                           pause_reason, expected_return, source, reason, indicator, changed_by)
  values (e.id, e.student_id, e.circle_id, e.center_id,
          private.state_label(e.attendance_state, e.pause_reason), private.state_label(p_state, p_pause_reason),
          p_pause_reason, p_expected_return, p_source, p_reason, p_indicator, (select auth.uid()));

  -- الإشعار، عدا من غيّر: مشرف المركز وأمير المراكز (مدير المركز)، ومشرف التحفيظ أو الدورات حسب نوع الحلقة،
  -- ومعلمو الحلقة الحاليون إن لم يكن التغيير يدوياً
  select p.full_name into v_student from public.students s join public.profiles p on p.id = s.profile_id where s.id = e.student_id;
  select c.name, c.type into v_circle, v_type from public.circles c where c.id = e.circle_id;
  v_title := 'تغيّر حالة تسجيل: ' || coalesce(v_student, '');
  v_body := coalesce(v_circle, '') || ': ' || private.state_label(e.attendance_state, e.pause_reason)
            || ' ← ' || private.state_label(p_state, p_pause_reason)
            || coalesce(' (' || p_reason || ')', '');
  for v_user in
    select m.user_id from public.center_memberships m
     where m.center_id = e.center_id and m.active and m.role in ('center_supervisor', 'centers_amir')
    union
    select g.user_id from public.user_global_roles g
     where g.role = case v_type when 'course' then 'courses_supervisor' else 'hifz_supervisor' end
    union
    select ct.user_id from public.circle_teachers ct
     where ct.circle_id = e.circle_id and (ct.valid_to is null or ct.valid_to >= v_today) and p_source <> 'manual'
  loop
    if v_user is distinct from (select auth.uid()) then
      perform private.notify(v_user, 'enrollment_state', v_title, v_body, '/students/' || e.student_id, 'enrollment', e.id);
    end if;
  end loop;
  return true;
end
$$;
revoke all on function private.state_label(text, text), private.apply_enrollment_state(uuid, text, text, date, text, text, jsonb)
  from public, anon, authenticated;

-- ---------------------------------------------------------------- التغيير اليدوي (المعلم لحلقته، والمشرف، ومدير المركز)
create function private.set_enrollment_state(
  p_enrollment uuid, p_state text, p_pause_reason text, p_expected_return date, p_reason text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.enrollments;
  v_today date;
begin
  select * into e from public.enrollments where id = p_enrollment;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('enrollments.state', e.circle_id);
  if p_state is null or p_state not in ('regular', 'paused', 'lapsed')
     or (p_state = 'paused' and coalesce(p_pause_reason, '') not in ('temporary', 'intermittent')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('state')));
  end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  -- الإجازة المؤقتة أقل من شهر: تاريخ العودة بعد اليوم وقبل تمام شهر
  v_today := private.center_today(e.center_id);
  if p_state = 'paused' and p_pause_reason = 'temporary'
     and (p_expected_return is null or p_expected_return <= v_today or p_expected_return >= (v_today + interval '1 month')::date) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('expected_return')));
  end if;
  return jsonb_build_object('changed',
    private.apply_enrollment_state(e.id, p_state, p_pause_reason, p_expected_return, 'manual', btrim(p_reason), null));
end
$$;

create function public.set_enrollment_state(
  p_enrollment uuid, p_state text, p_pause_reason text default null, p_expected_return date default null, p_reason text default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_enrollment_state(p_enrollment, p_state, p_pause_reason, p_expected_return, p_reason) $$;

revoke all on function private.set_enrollment_state(uuid, text, text, date, text), public.set_enrollment_state(uuid, text, text, date, text) from public, anon;
grant execute on function private.set_enrollment_state(uuid, text, text, date, text), public.set_enrollment_state(uuid, text, text, date, text) to authenticated;

-- ---------------------------------------------------------------- مسح الطالب (D233): السجل يُحذف تتابعياً مع التسجيل،
-- وإشعارات تغيّر الحالة (فيها اسم الطالب) تُحذف مع تسجيلها
create function private.enrollment_state_notifications_cleanup() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  delete from public.notifications where entity_type = 'enrollment' and entity_id = old.id and kind = 'enrollment_state';
  return old;
end
$$;
create trigger trg_enrollment_state_notifications_cleanup after delete on public.enrollments
  for each row execute function private.enrollment_state_notifications_cleanup();
revoke all on function private.enrollment_state_notifications_cleanup() from public, anon, authenticated;
