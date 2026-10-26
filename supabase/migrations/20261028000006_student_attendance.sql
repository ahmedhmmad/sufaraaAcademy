-- حضور الطلاب (قرارك بعد خطة v2): سجل يومي لكل طالب في الحلقة بإدخال المعلم (حاضر/غائب/متأخر/معذور).
-- لا يمنع تسجيل أعمال الطالب (لا ربط بين الحضور وـ create_work). يختلف عن حضور المعلم (الإقرار الرسمي).

create table public.student_attendance (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  work_date date not null,
  status text not null check (status in ('present', 'absent', 'late', 'excused')),
  note text check (char_length(note) <= 500),
  entered_by uuid not null,
  entered_at timestamptz not null default now(),
  client_op_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (student_id, circle_id, work_date)
);
create index student_attendance_circle_day_idx on public.student_attendance (circle_id, work_date);
create index student_attendance_student_idx on public.student_attendance (student_id, work_date);
create trigger trg_stamp before insert or update on public.student_attendance
  for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.student_attendance
  for each row execute function private.audit_row();

alter table public.student_attendance enable row level security;
alter table public.student_attendance force row level security;
create policy student_attendance_select on public.student_attendance for select to authenticated
  using (private.has_student_perm('attendance.read', student_id));
grant select on public.student_attendance to authenticated;

-- تسجيل حضور حلقة في يوم (دفعة): لكل طالب حالة واحدة، وإعادة الإرسال تحدّث الحالة (آخر إدخال يفوز، والتدقيق يحفظ التغيير)
-- p_items: [{student_id, status, note?}]
create function private.record_student_attendance(p_circle uuid, p_work_date date, p_items jsonb) returns jsonb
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
  v_n int := 0;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('attendance.write', p_circle);
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items')));
  end if;

  v_today := private.center_today(c.center_id);
  v_date := coalesce(p_work_date, v_today);
  if v_date > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date')));
  end if;
  if v_date < v_today then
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
  -- المعلم الفاعل يُقرّ بحضوره أولاً (كأعمال الطلاب)؛ المشرف ومن يسجّل الأيام السابقة معفيان
  if private.teaches_circle_for(v_actor, p_circle)
     and not private.has_circle_perm('recitation.edit_any', p_circle)
     and not private.has_permission('work.record_past_day', c.center_id)
     and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_attendance_required'));
  end if;

  for it in select * from jsonb_array_elements(p_items) loop
    begin
      v_student := (it ->> 'student_id')::uuid;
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
    insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, note, entered_by)
    values (v_student, p_circle, c.center_id, v_date, v_status, nullif(btrim(it ->> 'note'), ''), v_actor)
    on conflict (student_id, circle_id, work_date) do update
      set status = excluded.status, note = excluded.note, entered_by = excluded.entered_by, entered_at = now();
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('circle_id', p_circle, 'work_date', v_date, 'count', v_n);
end
$$;

-- شاشة الحلقة اليومية: تُضاف حالة حضور كل طالب (create or replace لنسخة migration 4)
create or replace function private.list_circle_day(p_circle uuid, p_date date) returns jsonb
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
        'attendance', (select jsonb_build_object('status', sa.status, 'note', sa.note)
                       from public.student_attendance sa where sa.student_id = s.id and sa.circle_id = c.id and sa.work_date = v_date),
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

-- ملخص حضور الطالب آخر 30 يوماً (للطالب وولي أمره والطاقم)
create function private.get_student_attendance_summary(p_student uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_center uuid; v_today date;
begin
  select home_center_id into v_center from public.students where id = p_student;
  if v_center is null then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('attendance.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'attendance.read'));
  end if;
  v_today := private.center_today(v_center);
  return (select jsonb_build_object(
      'days', 30,
      'present', count(*) filter (where status = 'present'),
      'late', count(*) filter (where status = 'late'),
      'absent', count(*) filter (where status = 'absent'),
      'excused', count(*) filter (where status = 'excused'))
    from public.student_attendance where student_id = p_student and work_date > v_today - 30);
end
$$;

create function public.record_student_attendance(p_circle uuid, p_items jsonb, p_work_date date default null)
returns jsonb language sql security invoker set search_path = '' as $$ select private.record_student_attendance(p_circle, p_work_date, p_items) $$;
create function public.get_student_attendance_summary(p_student uuid)
returns jsonb language sql security invoker set search_path = '' as $$ select private.get_student_attendance_summary(p_student) $$;

revoke all on function
  private.record_student_attendance(uuid, date, jsonb), private.get_student_attendance_summary(uuid),
  public.record_student_attendance(uuid, jsonb, date), public.get_student_attendance_summary(uuid)
  from public, anon, authenticated;
grant execute on function
  private.record_student_attendance(uuid, date, jsonb), private.get_student_attendance_summary(uuid),
  public.record_student_attendance(uuid, jsonb, date), public.get_student_attendance_summary(uuid)
  to authenticated;
