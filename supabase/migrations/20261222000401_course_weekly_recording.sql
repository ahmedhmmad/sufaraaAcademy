-- spec/115: التسجيل الأسبوعي للمعلم في الدورات (يعدّل D245 للدورات).
-- الأسبوع سجل واحد للدورة (الدروس المنجزة، وسورة الدورة، وعدد اللقاءات)، وحضور كل طالب في weekly_attendance كما هو:
-- حاضر = كل اللقاءات، وغائب = لا لقاء، وجزئي = بينهما.

alter table public.circles add column has_current_surah boolean;
comment on column public.circles.has_current_surah is 'سورة حالية للدورة: null تلقائي (كل الدورات عدا التفسير)، أو قرار الإدارة';

create table public.course_week_records (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  week_start date not null,
  week_end date not null,
  lessons text not null check (char_length(btrim(lessons)) between 1 and 2000),
  current_surah smallint check (current_surah between 1 and 114),
  sessions_count smallint not null check (sessions_count between 1 and 7),
  entered_by uuid not null,
  entered_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (week_end = week_start + 6),
  unique (circle_id, week_end)
);
alter table public.course_week_records enable row level security;
alter table public.course_week_records force row level security;
create policy course_week_records_select on public.course_week_records for select to authenticated
  using (private.has_circle_perm('circles.read', circle_id));
revoke all on public.course_week_records from anon, authenticated;
grant select on public.course_week_records to authenticated;
create trigger trg_stamp before insert or update on public.course_week_records for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.course_week_records for each row execute function private.audit_row();

-- ---------------------------------------------------------------- مركز الركيزة مستثنى (لا دورات فيه، وما يظهر خطأ بيانات)
create function private.is_rakeeza_center(p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.centers c where c.id = p_center and c.code = 'RKZ3')
      or exists (select 1 from private.rakeeza_settings s where s.center_id = p_center)
$$;

-- الدورة أسبوعية عند إنشائها أو تحويل حلقة إليها؛ ودورة تصير حلقة تحفيظ تعود يومية. ومفتاح الإدارة (D245) يبقى يعمل
create function private.circle_default_recording_mode() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.type is not distinct from old.type then return new; end if;
  if new.type = 'course' and not private.is_rakeeza_center(new.center_id) then
    new.recording_mode := 'weekly';
    new.recording_mode_since := private.center_today(new.center_id);
  elsif tg_op = 'UPDATE' and new.type <> 'course' and new.recording_mode = 'weekly' then
    new.recording_mode := 'daily';
    new.recording_mode_since := private.center_today(new.center_id);
  end if;
  return new;
end
$$;
create trigger trg_circle_default_recording_mode before insert or update of type on public.circles
  for each row execute function private.circle_default_recording_mode();

-- ---------------------------------------------------------------- سورة الدورة الحالية: كل الدورات عدا التفسير
create function private.circle_has_surah(p_circle uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select c.type = 'course' and coalesce(c.has_current_surah,
           concat_ws(' ', c.name, c.group_note, c.curriculum, p.name, co.title, co.subject) not like '%تفسير%')
    from public.circles c
    left join public.programs p on p.id = c.program_id
    left join public.courses co on co.circle_id = c.id
   where c.id = p_circle
$$;

create function private.set_circle_current_surah(p_circle uuid, p_enabled boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found or c.type <> 'course' then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  update public.circles set has_current_surah = p_enabled where id = p_circle;
  return jsonb_build_object('circle_id', p_circle, 'has_current_surah', private.circle_has_surah(p_circle));
end
$$;
create function public.set_circle_current_surah(p_circle uuid, p_enabled boolean) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.set_circle_current_surah(p_circle, p_enabled) $$;

-- ---------------------------------------------------------------- موعد الأسبوع التالي للدورة
-- 7 أيام بعد آخر أسبوع، وبعد آخر يوم سُجّل يومياً (قبل التحويل)، فلا يُحسب يوم في الاثنين
create function private.course_week_due(p_circle uuid) returns date
language sql stable security definer set search_path = ''
as $$
  select greatest(
    (select max(w.week_end) + 7 from public.weekly_attendance w where w.circle_id = c.id),
    (select max(a.work_date) + 7 from public.student_attendance a where a.circle_id = c.id and a.work_date <= private.center_today(c.center_id)))
  from public.circles c where c.id = p_circle
$$;

-- ---------------------------------------------------------------- شاشة أسبوع الدورة
-- بلا تاريخ: الأسبوع الأخير حتى موعد التالي (للتعديل)، وإلا أسبوع جديد ينتهي اليوم. وبتاريخ (للإدارة): أسبوعه المسجَّل أو أسبوع ينتهي به
create function private.get_course_week(p_circle uuid, p_date date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
  v_today date;
  v_last date;
  v_end date;
  v_due date;
  v_exists boolean;
  v_admin boolean;
  r public.course_week_records;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  if c.type <> 'course' or c.recording_mode <> 'weekly' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_weekly'));
  end if;
  v_today := private.center_today(c.center_id);
  v_admin := private.has_permission('work.record_past_day', c.center_id);
  select max(week_end) into v_last from public.weekly_attendance where circle_id = p_circle;
  if p_date is not null and v_admin then
    v_end := coalesce((select min(week_end) from public.weekly_attendance
                        where circle_id = p_circle and week_end between p_date and p_date + 6), least(p_date, v_today));
  elsif v_last is not null and v_today < v_last + 7 then
    v_end := v_last;
  else
    v_end := v_today;
  end if;
  v_exists := exists (select 1 from public.weekly_attendance where circle_id = p_circle and week_end = v_end);
  v_due := private.course_week_due(p_circle);
  select * into r from public.course_week_records where circle_id = p_circle and week_end = v_end;
  return jsonb_build_object(
    'start', v_end - 6, 'end', v_end, 'today', v_today, 'next_due', v_due, 'recorded', v_exists,
    -- أسبوع جديد لم يحن: يظهر موعده بلا نموذج
    'open', v_exists or (v_admin and p_date is not null) or v_due is null or v_end >= v_due,
    'can_edit', v_admin or not v_exists or (v_end = v_last and v_today < v_end + 7),
    'has_surah', private.circle_has_surah(p_circle),
    'sessions_default', greatest(1, private.circle_scheduled_days(p_circle, v_end - 6, v_end)),
    'previous_surah', (select w.current_surah from public.course_week_records w
                        where w.circle_id = p_circle and w.week_end < v_end and w.current_surah is not null order by w.week_end desc limit 1),
    'record', case when r.id is null then null else jsonb_build_object('lessons', r.lessons, 'current_surah', r.current_surah,
                                                                       'sessions_count', r.sessions_count, 'version', r.version) end);
end
$$;
create function public.get_course_week(p_circle uuid, p_date date default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.get_course_week(p_circle, p_date) $$;

-- ---------------------------------------------------------------- حفظ الأسبوع كاملاً في معاملة واحدة
-- p_items: [{student_id, days_present, days_absent, note?, base_version?}] ومجموع كل طالب = عدد اللقاءات
create function private.record_course_week(p_circle uuid, p_week_end date, p_lessons text, p_surah int, p_sessions int, p_items jsonb, p_base_version int)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  r public.course_week_records;
  v_end date;
  v_lessons text := btrim(coalesce(p_lessons, ''));
  v_surah int := p_surah;
  v_att jsonb;
begin
  select * into c from public.circles where id = p_circle for no key update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('attendance.write', p_circle);
  if c.type <> 'course' or c.recording_mode <> 'weekly' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_weekly'));
  end if;
  if char_length(v_lessons) not between 1 and 2000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('week_lessons')));
  end if;
  if p_sessions is null or p_sessions not between 1 and 7 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('meetings_count')));
  end if;
  if not private.circle_has_surah(p_circle) then v_surah := null; end if;
  if v_surah is not null and v_surah not between 1 and 114 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('surah')));
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0
     or exists (select 1 from jsonb_array_elements(p_items) i
                 where jsonb_typeof(i -> 'days_present') is distinct from 'number' or jsonb_typeof(i -> 'days_absent') is distinct from 'number'
                    or (i ->> 'days_present')::numeric + (i ->> 'days_absent')::numeric <> p_sessions) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('attendance')));
  end if;
  v_end := coalesce(p_week_end, private.center_today(c.center_id));

  select * into r from public.course_week_records where circle_id = p_circle and week_end = v_end;
  if found then
    if p_base_version is distinct from r.version then
      perform private.raise_error('stale_version', jsonb_build_object('version', r.version));
    end if;
    update public.course_week_records
       set lessons = v_lessons, current_surah = v_surah, sessions_count = p_sessions, entered_by = (select auth.uid()), entered_at = now()
     where id = r.id returning * into r;
  else
    insert into public.course_week_records (circle_id, center_id, week_start, week_end, lessons, current_surah, sessions_count, entered_by)
    values (p_circle, c.center_id, v_end - 6, v_end, v_lessons, v_surah, p_sessions, (select auth.uid()))
    returning * into r;
  end if;
  -- المواعيد والقفل وتخطي المتوقف والمنقطع: قواعد الحضور الأسبوعي نفسها، ورفضها يلغي الأسبوع كله
  v_att := private.record_weekly_attendance(p_circle, v_end, p_items, null);
  return v_att || jsonb_build_object('version', r.version);
end
$$;
create function public.record_course_week(p_circle uuid, p_week_end date, p_lessons text, p_surah int, p_sessions int, p_items jsonb, p_base_version int default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.record_course_week(p_circle, p_week_end, p_lessons, p_surah, p_sessions, p_items, p_base_version) $$;

revoke all on function private.is_rakeeza_center(uuid), private.circle_default_recording_mode(), private.circle_has_surah(uuid), private.course_week_due(uuid),
  private.set_circle_current_surah(uuid, boolean), public.set_circle_current_surah(uuid, boolean),
  private.get_course_week(uuid, date), public.get_course_week(uuid, date),
  private.record_course_week(uuid, date, text, int, int, jsonb, int), public.record_course_week(uuid, date, text, int, int, jsonb, int)
  from public, anon, authenticated;
grant execute on function private.set_circle_current_surah(uuid, boolean), public.set_circle_current_surah(uuid, boolean),
  private.get_course_week(uuid, date), public.get_course_week(uuid, date),
  private.record_course_week(uuid, date, text, int, int, jsonb, int), public.record_course_week(uuid, date, text, int, int, jsonb, int)
  to authenticated;

-- ---------------------------------------------------------------- تعديل الدوال القائمة (استبدال في نصها كما في D245)
do $patch$
declare
  v_def text;
  r record;
begin
  for r in select * from (values
    -- الحد الأعلى: لقاءات الأسبوع كما كتبها المعلم، وإلا جدول الحلقة
    ('private.record_weekly_attendance(uuid, date, jsonb, uuid)',
     '  v_max := private.circle_scheduled_days(p_circle, v_end - 6, v_end);',
     '  v_max := coalesce((select w.sessions_count from public.course_week_records w where w.circle_id = p_circle and w.week_end = v_end),' || E'\n'
     || '                    private.circle_scheduled_days(p_circle, v_end - 6, v_end));' || E'\n'
     -- أيام سُجّلت يومياً قبل التحويل لا تدخل في أسبوع جديد
     || '  if c.type = ''course'' and not exists (select 1 from public.weekly_attendance where circle_id = p_circle and week_end = v_end)' || E'\n'
     || '     and exists (select 1 from public.student_attendance a where a.circle_id = p_circle and a.work_date between v_end - 6 and v_end) then' || E'\n'
     || '    perform private.raise_error(''invalid_state'', jsonb_build_object(''reason'', ''week_overlaps_daily'', ''next_due'', private.course_week_due(p_circle)));' || E'\n'
     || '  end if;'),
    -- تعديل أسبوع قائم متاح حتى موعد التالي (ق-2) ولو تجاوز نافذة التسجيل المتأخر
    ('private.record_weekly_attendance(uuid, date, jsonb, uuid)',
     '  if v_end < v_today and v_today - v_end > private.teacher_backdate_days(c.center_id) and not v_admin then',
     '  if v_end < v_today and v_today - v_end > private.teacher_backdate_days(c.center_id) and not v_admin' || E'\n'
     || '     and not exists (select 1 from public.weekly_attendance where circle_id = p_circle and week_end = v_end) then'),
    ('private.circle_week_status(uuid)',
     '  v_due := case when v_last is null then v_today else v_last + 7 end;',
     '  v_due := coalesce(case when c.type = ''course'' then private.course_week_due(p_circle) else v_last + 7 end, v_today);'),
    ('private.teacher_weekly_due(uuid[])',
     'coalesce(l.last_end + 7, private.center_today(c.center_id)) as due',
     'coalesce(case when c.type = ''course'' then private.course_week_due(c.id) else l.last_end + 7 end, private.center_today(c.center_id)) as due')
  ) t(fn, old, new) loop
    v_def := pg_get_functiondef(r.fn::regprocedure);
    if (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old) <> 1 then
      raise exception 'spec/115: موضع الاستبدال في % غير متوقع: %', r.fn, r.old;
    end if;
    execute replace(v_def, r.old, r.new);
  end loop;
end
$patch$;
