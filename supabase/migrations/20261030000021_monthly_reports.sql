-- التقرير الشهري للحلقة (D75): يُبنى تلقائياً من أعمال الطلاب المسجَّلة في الشهر وحضورهم (لا إدخال يدوي للأرقام)،
-- والمعلم يضيف ملاحظاته لكل طالب، ثم يعتمد الإدارة التقرير. التقرير المعتمد لا يُعدَّل ولا يُعاد حسابه.
-- الأرقام: الحفظ الجديد والمراجعة بالأرباع (D5)، وأيام الحضور من student_attendance، وإتمام القرآن من إتمام الجزء 30.

create table public.monthly_reports (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  teacher_id uuid not null,
  period date not null check (extract(day from period) = 1),
  memorization_time text check (char_length(memorization_time) <= 120),
  status text not null default 'draft' check (status in ('draft', 'approved')),
  approved_by uuid,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (circle_id, period),
  check ((status = 'approved') = (approved_at is not null))
);
create index monthly_reports_center_idx on public.monthly_reports (center_id, period);
create trigger trg_stamp before insert or update on public.monthly_reports for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.monthly_reports for each row execute function private.audit_row();

create table public.monthly_report_rows (
  report_id uuid not null references public.monthly_reports (id) on delete cascade,
  student_id uuid not null references public.students (id),
  new_quarters int not null default 0 check (new_quarters >= 0),
  review_quarters int not null default 0 check (review_quarters >= 0),
  attendance_days int not null default 0 check (attendance_days >= 0),
  completed_quran boolean not null default false,
  teacher_notes text check (char_length(teacher_notes) <= 1000),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  primary key (report_id, student_id)
);
create trigger trg_stamp before insert or update on public.monthly_report_rows for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.monthly_report_rows for each row execute function private.audit_row();

alter table public.monthly_reports enable row level security;
alter table public.monthly_reports force row level security;
alter table public.monthly_report_rows enable row level security;
alter table public.monthly_report_rows force row level security;
create policy monthly_reports_select on public.monthly_reports for select to authenticated
  using (private.has_circle_perm('recitation.write', circle_id) or private.has_permission('circles.manage', center_id));
create policy monthly_report_rows_select on public.monthly_report_rows for select to authenticated
  using (exists (select 1 from public.monthly_reports r where r.id = report_id
                 and (private.has_circle_perm('recitation.write', r.circle_id) or private.has_permission('circles.manage', r.center_id))));
revoke all on public.monthly_reports, public.monthly_report_rows from anon, authenticated;
grant select on public.monthly_reports, public.monthly_report_rows to authenticated;

-- ---------------------------------------------------------------- الحساب من السجلات
-- يُنشئ التقرير أو يحدّث مسودته من السجلات الحالية، ويحفظ ملاحظات المعلم الموجودة. التقرير المعتمد لا يُعاد حسابه.
create function private.build_monthly_report(p_circle uuid, p_period date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  r public.monthly_reports;
  v_start date;
  v_end date;
  v_teacher uuid := (select auth.uid());
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  if p_period is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period'))); end if;
  v_start := date_trunc('month', p_period)::date;
  v_end := (v_start + interval '1 month')::date;

  select * into r from public.monthly_reports where circle_id = p_circle and period = v_start for update;
  if found and r.status = 'approved' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved'));
  end if;
  if not found then
    insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
    values (p_circle, c.center_id, coalesce(
              (select ct.user_id from public.circle_teachers ct where ct.circle_id = p_circle and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
              v_teacher), v_start)
    returning * into r;
  end if;

  -- صفوف الطلاب المسجَّلين في الحلقة خلال الشهر، مع ملاحظات المعلم المحفوظة
  insert into public.monthly_report_rows (report_id, student_id, new_quarters, review_quarters, attendance_days, completed_quran)
  select r.id, e.student_id,
    coalesce((select sum(w.quarters) from public.student_work w where w.student_id = e.student_id and w.circle_id = p_circle
              and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end), 0),
    coalesce((select sum(w.quarters) from public.student_work w where w.student_id = e.student_id and w.circle_id = p_circle
              and w.kind = 'review' and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end), 0),
    (select count(*) from public.student_attendance a where a.student_id = e.student_id and a.circle_id = p_circle
       and a.status in ('present', 'late') and a.work_date >= v_start and a.work_date < v_end),
    exists (select 1 from public.student_juz_completions j where j.student_id = e.student_id and j.juz = 30)
  from public.enrollments e
  where e.circle_id = p_circle and e.start_date < v_end and (e.end_date is null or e.end_date >= v_start)
  on conflict (report_id, student_id) do update set
    new_quarters = excluded.new_quarters, review_quarters = excluded.review_quarters,
    attendance_days = excluded.attendance_days, completed_quran = excluded.completed_quran;

  -- من غادر الحلقة خلال الشهر ولا صفوف له: يُحذف صفه من المسودة (ملاحظاته تُحذف معه)
  delete from public.monthly_report_rows rr where rr.report_id = r.id
    and not exists (select 1 from public.enrollments e where e.student_id = rr.student_id and e.circle_id = p_circle
                    and e.start_date < v_end and (e.end_date is null or e.end_date >= v_start));
  return private.get_monthly_report(r.id);
end
$$;

create function private.set_monthly_report_note(p_report uuid, p_student uuid, p_notes text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.monthly_reports;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved')); end if;
  perform private.require_circle_perm('recitation.write', r.circle_id);
  update public.monthly_report_rows set teacher_notes = nullif(btrim(p_notes), '')
  where report_id = p_report and student_id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  return private.get_monthly_report(p_report);
end
$$;

create function private.approve_monthly_report(p_report uuid, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.monthly_reports;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', r.center_id);
  if r.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_already_approved')); end if;
  perform private.check_version(p_expected, r.version);
  update public.monthly_reports set status = 'approved', approved_by = (select auth.uid()), approved_at = now()
  where id = p_report;
  return private.get_monthly_report(p_report);
end
$$;

create function private.get_monthly_report(p_report uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  r public.monthly_reports;
  c public.circles;
begin
  select * into r from public.monthly_reports where id = p_report;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_circle_perm('recitation.write', r.circle_id) or private.has_permission('circles.manage', r.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.write'));
  end if;
  select * into c from public.circles where id = r.circle_id;
  return jsonb_build_object(
    'report', to_jsonb(r),
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type),
    'center', (select jsonb_build_object('id', ce.id, 'name', ce.name) from public.centers ce where ce.id = r.center_id),
    'teacher', (select p.full_name from public.profiles p where p.id = r.teacher_id),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('student_id', rr.student_id, 'name', p.full_name, 'new_quarters', rr.new_quarters,
        'review_quarters', rr.review_quarters, 'attendance_days', rr.attendance_days, 'completed_quran', rr.completed_quran,
        'teacher_notes', rr.teacher_notes) order by p.full_name)
      from public.monthly_report_rows rr join public.students s on s.id = rr.student_id join public.profiles p on p.id = s.profile_id
      where rr.report_id = r.id), '[]'),
    'can_manage', private.has_permission('circles.manage', r.center_id),
    'can_edit', r.status = 'draft' and private.has_circle_perm('recitation.write', r.circle_id)
  );
end
$$;

-- قائمة تقارير حلقات الشهر (لمن يحق له رؤية الحلقة)
create function private.list_monthly_reports(p_center uuid, p_period date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'period', r.period, 'status', r.status, 'circle', c.name,
           'circle_id', c.id, 'center', ce.name, 'circle_type', c.type, 'students', (select count(*) from public.monthly_report_rows rr where rr.report_id = r.id))
           order by ce.name, c.name), '[]')
  from public.monthly_reports r
  join public.circles c on c.id = r.circle_id
  join public.centers ce on ce.id = r.center_id
  where (p_center is null or r.center_id = p_center)
    and (p_period is null or r.period = date_trunc('month', p_period)::date)
    and (private.has_permission('circles.manage', r.center_id) or private.has_circle_perm('recitation.write', r.circle_id))
$$;

-- ---------------------------------------------------------------- واجهات عامة
create function public.build_monthly_report(p_circle uuid, p_period date) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.build_monthly_report(p_circle, p_period) $$;
create function public.set_monthly_report_note(p_report uuid, p_student uuid, p_notes text) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_monthly_report_note(p_report, p_student, p_notes) $$;
create function public.approve_monthly_report(p_report uuid, p_expected int default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.approve_monthly_report(p_report, p_expected) $$;
create function public.get_monthly_report(p_report uuid) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.get_monthly_report(p_report) $$;
create function public.list_monthly_reports(p_center uuid default null, p_period date default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.list_monthly_reports(p_center, p_period) $$;

revoke all on function private.build_monthly_report(uuid, date), private.set_monthly_report_note(uuid, uuid, text),
  private.approve_monthly_report(uuid, int), private.get_monthly_report(uuid), private.list_monthly_reports(uuid, date) from public, anon;
grant execute on function private.build_monthly_report(uuid, date), private.set_monthly_report_note(uuid, uuid, text),
  private.approve_monthly_report(uuid, int), private.get_monthly_report(uuid), private.list_monthly_reports(uuid, date) to authenticated;
revoke all on function public.build_monthly_report(uuid, date), public.set_monthly_report_note(uuid, uuid, text),
  public.approve_monthly_report(uuid, int), public.get_monthly_report(uuid), public.list_monthly_reports(uuid, date) from public, anon;
grant execute on function public.build_monthly_report(uuid, date), public.set_monthly_report_note(uuid, uuid, text),
  public.approve_monthly_report(uuid, int), public.get_monthly_report(uuid), public.list_monthly_reports(uuid, date) to authenticated;
