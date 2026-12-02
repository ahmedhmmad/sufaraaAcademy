-- D243 / spec/100 المرحلة ب: الكشف اليومي لحالة التسجيل، والعودة بالحضور، والإنهاء الشهري للمنقطع، وإشعار يومي لكل حلقة.
-- كل تغيير تلقائي يُطبَّق مباشرة دون موافقة، ويُجمع في إشعار يومي واحد لكل حلقة (التغيير اليدوي يُبلَّغ فوراً كما في المرحلة أ).
-- الحدود من centers.settings: enrollment_intermittent_min_rate (افتراضي 50)، وenrollment_lapse_months (افتراضي 1).

alter table public.enrollment_state_log add column notified_at timestamptz;
update public.enrollment_state_log set notified_at = changed_at where notified_at is null;

-- ---------------------------------------------------------------- المستلمون
create function private.enrollment_state_recipients(p_circle uuid, p_with_teachers boolean) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select m.user_id from public.center_memberships m join public.circles c on c.id = p_circle
   where m.center_id = c.center_id and m.active and m.role in ('center_supervisor', 'centers_amir')
  union
  select g.user_id from public.user_global_roles g join public.circles c on c.id = p_circle
   where g.role = case c.type when 'course' then 'courses_supervisor' else 'hifz_supervisor' end
  union
  select ct.user_id from public.circle_teachers ct join public.circles c on c.id = p_circle
   where p_with_teachers and ct.circle_id = p_circle
     and ct.valid_from <= private.center_today(c.center_id)
     and (ct.valid_to is null or ct.valid_to >= private.center_today(c.center_id))
$$;

-- ---------------------------------------------------------------- التطبيق: اليدوي يُبلَّغ فوراً، والتلقائي ينتظر الإشعار اليومي
create or replace function private.apply_enrollment_state(
  p_enrollment uuid, p_state text, p_pause_reason text, p_expected_return date,
  p_source text, p_reason text, p_indicator jsonb
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  e public.enrollments;
  v_student text;
  v_circle text;
  v_today date;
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
                                           pause_reason, expected_return, source, reason, indicator, changed_by, notified_at)
  values (e.id, e.student_id, e.circle_id, e.center_id,
          private.state_label(e.attendance_state, e.pause_reason), private.state_label(p_state, p_pause_reason),
          p_pause_reason, p_expected_return, p_source, p_reason, p_indicator, (select auth.uid()),
          case when p_source = 'manual' then now() end);

  if p_source = 'manual' then
    select p.full_name into v_student from public.students s join public.profiles p on p.id = s.profile_id where s.id = e.student_id;
    select c.name into v_circle from public.circles c where c.id = e.circle_id;
    for v_user in select private.enrollment_state_recipients(e.circle_id, false) loop
      if v_user is distinct from (select auth.uid()) then
        perform private.notify(v_user, 'enrollment_state', 'تغيّر حالة تسجيل: ' || coalesce(v_student, ''),
          coalesce(v_circle, '') || ': ' || private.state_label(e.attendance_state, e.pause_reason)
            || ' ← ' || private.state_label(p_state, p_pause_reason) || coalesce(' (' || p_reason || ')', ''),
          '/students/' || e.student_id, 'enrollment', e.id);
      end if;
    end loop;
  end if;
  return true;
end
$$;

-- ---------------------------------------------------------------- العودة بالحضور: المنقطع والمجاز يعودان «مسجّلَين» بأول حضور بعد بدء حالتهما
-- (المتقطّع يعود بالنسبة في الكشف اليومي)
create function private.enrollment_state_on_attendance() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  e public.enrollments;
begin
  if new.status = 'absent' then return new; end if;
  select * into e from public.enrollments
   where student_id = new.student_id and circle_id = new.circle_id and status = 'active'
     and (attendance_state = 'lapsed' or pause_reason = 'temporary')
     and new.work_date >= coalesce(state_since, start_date);
  if found then
    perform private.apply_enrollment_state(e.id, 'regular', null, null, 'attendance', 'حضر',
      jsonb_build_object('present_on', new.work_date));
  end if;
  return new;
end
$$;
create trigger trg_enrollment_state_on_attendance after insert or update of status on public.student_attendance
  for each row execute function private.enrollment_state_on_attendance();

-- ---------------------------------------------------------------- الكشف اليومي
create function private.enrollment_state_tick() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  v_today date;
  v_rate int;
  v_months int;
  v_last date;
  v_met int;
  v_att int;
  n_end int := 0;
  n_lapse int := 0;
  n_int int := 0;
  n_back int := 0;
begin
  for r in
    select e.*, c.center_id as c_center, ce.settings as c_settings
      from public.enrollments e
      join public.circles c on c.id = e.circle_id
      join public.centers ce on ce.id = c.center_id
     where e.status = 'active'
     order by e.id
  loop
    v_today := private.center_today(r.c_center);
    v_rate := coalesce(nullif(r.c_settings ->> 'enrollment_intermittent_min_rate', '')::int, 50);
    v_months := coalesce(nullif(r.c_settings ->> 'enrollment_lapse_months', '')::int, 1);

    -- (١) الإنهاء الشهري: منقطع منذ شهر سابق للشهر الماضي، ولم يحضر بعدها (الحضور يعيده مسجّلاً)
    if r.attendance_state = 'lapsed'
       and r.state_since < (date_trunc('month', v_today) - interval '1 month')::date then
      update public.enrollments set status = 'ended', end_date = greatest(start_date, v_today) where id = r.id;
      insert into public.enrollment_state_log (enrollment_id, student_id, circle_id, center_id, from_state, to_state,
                                               source, reason, indicator)
      values (r.id, r.student_id, r.circle_id, r.center_id, 'منقطع', 'انتهى التسجيل', 'monthly_end',
              'منقطع ولم يحضر طوال الشهر التالي', jsonb_build_object('lapsed_since', r.state_since));
      n_end := n_end + 1;
      continue;
    end if;

    -- (٢) منقطع: لا حضور شهراً كاملاً من آخر حضور (أو بداية التسجيل، أو آخر تغيير يدوي)
    select max(sa.work_date) into v_last from public.student_attendance sa
     where sa.student_id = r.student_id and sa.circle_id = r.circle_id and sa.status <> 'absent';
    v_last := greatest(v_last, r.start_date, (r.state_manual_at at time zone 'UTC')::date);
    if r.attendance_state <> 'lapsed' and (v_last + make_interval(months => v_months))::date <= v_today then
      perform private.apply_enrollment_state(r.id, 'lapsed', null, null, 'auto', 'لم يحضر شهراً كاملاً',
        jsonb_build_object('last_seen', v_last));
      n_lapse := n_lapse + 1;
      continue;
    end if;

    -- (٣) المتقطّع: نسبة الحضور في آخر 4 أسابيع من أيام انعقاد الحلقة (4 أيام على الأقل)
    if r.attendance_state = 'lapsed' or r.pause_reason = 'temporary' then continue; end if;
    select count(*)::int,
           count(*) filter (where exists (select 1 from public.student_attendance sa
                                           where sa.student_id = r.student_id and sa.circle_id = r.circle_id
                                             and sa.work_date = d.d and sa.status <> 'absent'))::int
      into v_met, v_att
      from generate_series(greatest(v_today - 28, r.start_date), v_today - 1, interval '1 day') d(d)
     where private.circle_met_on(r.circle_id, d.d::date);
    if v_met < 4 then continue; end if;
    if r.attendance_state = 'regular' and v_att >= 1 and v_att * 100 < v_rate * v_met
       and (r.state_manual_at is null or (r.state_manual_at at time zone 'UTC')::date <= v_today - 28) then
      perform private.apply_enrollment_state(r.id, 'paused', 'intermittent', null, 'auto', 'دوام متقطّع',
        jsonb_build_object('attended', v_att, 'met', v_met));
      n_int := n_int + 1;
    elsif r.pause_reason = 'intermittent' and v_att * 100 >= v_rate * v_met then
      perform private.apply_enrollment_state(r.id, 'regular', null, null, 'auto', 'انتظم دوامه',
        jsonb_build_object('attended', v_att, 'met', v_met));
      n_back := n_back + 1;
    end if;
  end loop;

  perform private.enrollment_state_digest();
  return jsonb_build_object('ended', n_end, 'lapsed', n_lapse, 'intermittent', n_int, 'regular', n_back);
end
$$;

-- ---------------------------------------------------------------- الإشعار اليومي: إشعار واحد لكل حلقة بتغييراتها التلقائية
create function private.enrollment_state_digest() returns int
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  v_user uuid;
  n int := 0;
begin
  for r in
    select l.circle_id, c.name as circle_name, count(*)::int as cnt,
           string_agg(p.full_name || ': ' || l.from_state || ' ← ' || l.to_state, E'\n' order by l.changed_at, l.id) as body,
           array_agg(l.id) as ids
      from public.enrollment_state_log l
      join public.circles c on c.id = l.circle_id
      join public.students s on s.id = l.student_id
      join public.profiles p on p.id = s.profile_id
     where l.notified_at is null
     group by l.circle_id, c.name
  loop
    for v_user in select private.enrollment_state_recipients(r.circle_id, true) loop
      perform private.notify(v_user, 'enrollment_state',
        'حالات التسجيل في ' || r.circle_name || ' (' || r.cnt || ')', left(r.body, 2000),
        '/circles/' || r.circle_id, 'circle', r.circle_id);
    end loop;
    update public.enrollment_state_log set notified_at = now() where id = any (r.ids);
    n := n + 1;
  end loop;
  return n;
end
$$;

revoke all on function private.enrollment_state_recipients(uuid, boolean), private.enrollment_state_on_attendance(),
  private.enrollment_state_tick(), private.enrollment_state_digest() from public, anon, authenticated;

select cron.schedule('enrollment-state-tick', '0 21 * * *', 'select private.enrollment_state_tick()');
