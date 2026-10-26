-- 3C: جداول الجدولة وحضور المعلم وأعمال الطلاب والإغلاق والتقدم (خطة المرحلة 3 v2، spec/06 §2 المعدَّل).
-- كل الكتابة عبر RPC (20261028000004). لا امتياز INSERT/UPDATE/DELETE لأي دور API.

-- ---------------------------------------------------------------- أدوات
create function private.center_today(p_center uuid) returns date
language sql stable security definer set search_path = ''
as $$ select (now() at time zone coalesce((select timezone from public.centers where id = p_center), 'UTC'))::date $$;

-- ---------------------------------------------------------------- جدول الحلقات
-- أيام انعقاد الحلقة (ISO: 1 = الإثنين ... 7 = الأحد). المعلمون يُسندون عبر circle_teachers.
create table public.circle_schedule_slots (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id),
  weekday smallint not null check (weekday between 1 and 7),
  valid_from date not null default current_date,
  valid_to date,
  created_at timestamptz not null default now(),
  created_by uuid,
  check (valid_to is null or valid_to >= valid_from)
);
create unique index circle_schedule_slots_active on public.circle_schedule_slots (circle_id, weekday) where valid_to is null;
create index circle_schedule_slots_circle_idx on public.circle_schedule_slots (circle_id);
create trigger trg_audit after insert or update or delete on public.circle_schedule_slots
  for each row execute function private.audit_row();

-- حلقة لم تنعقد في يوم بعينه: لا تعني غياب المعلم، ولا يُستنتج منها شيء عن حضوره
create table public.circle_cancellations (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id),
  work_date date not null,
  reason text not null check (char_length(btrim(reason)) between 3 and 300),
  created_at timestamptz not null default now(),
  created_by uuid,
  unique (circle_id, work_date)
);
create trigger trg_audit after insert or update or delete on public.circle_cancellations
  for each row execute function private.audit_row();

-- أيام الاستحقاق: هل لهذا المعلم حلقة منعقدة مجدولة في هذا اليوم؟ (تكليف ساري + يوم مجدول + لم تُلغَ)
create function private.teacher_due_circles(p_user uuid, p_date date)
returns table (circle_id uuid, center_id uuid)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.center_id
  from public.circle_teachers ct
  join public.circles c on c.id = ct.circle_id and c.active
  join public.center_memberships m on m.user_id = ct.user_id and m.center_id = c.center_id and m.role = 'teacher' and m.active
  where ct.user_id = p_user
    and ct.valid_from <= p_date and (ct.valid_to is null or ct.valid_to >= p_date)
    and exists (
      select 1 from public.circle_schedule_slots s
      where s.circle_id = c.id and s.weekday = extract(isodow from p_date)::smallint
        and s.valid_from <= p_date and (s.valid_to is null or s.valid_to >= p_date))
    and not exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = p_date)
$$;

-- ---------------------------------------------------------------- حضور المعلم
-- إقرار المعلم بالحضور هو السجل الرسمي: سجل واحد لكل معلم في اليوم. الغياب لا يُخزَّن: يُشتق (انظر list_teacher_attendance)،
-- ما لم يصحّحه مخوَّل بسجل صريح (excused/present/absent) مع سبب.
create table public.teacher_attendance (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id),
  center_id uuid not null references public.centers (id),
  work_date date not null,
  status text not null default 'present' check (status in ('present', 'absent', 'excused')),
  source text not null default 'self' check (source in ('self', 'correction')),
  correction_reason text check (char_length(correction_reason) between 3 and 500),
  corrected_by uuid,
  client_op_id uuid,
  import_job_id uuid,
  entered_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (user_id, work_date),
  check ((source = 'correction') = (correction_reason is not null))
);
create unique index teacher_attendance_op on public.teacher_attendance (created_by, client_op_id) where client_op_id is not null;
create index teacher_attendance_center_idx on public.teacher_attendance (center_id, work_date);
create trigger trg_stamp before insert or update on public.teacher_attendance
  for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.teacher_attendance
  for each row execute function private.audit_row();

-- ---------------------------------------------------------------- أعمال الطلاب
-- ثلاثة أنواع مستقلة: حفظ جديد، ومراجعة، وواجب جديد. الاختبارات خارج هذا الجدول. المقدار بالأرباع (ربع صفحة = 1)،
-- يدخله المعلم يدوياً، والموضع القرآني اختياري. الواجب لا يزيد الرصيد: إنجازه سجل حفظ منفصل يشير إليه (fulfills_id).
create table public.student_work (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  teacher_id uuid references public.profiles (id),
  entered_by uuid not null,
  work_date date not null,
  entered_at timestamptz not null default now(),
  kind text not null check (kind in ('new_memorization', 'review', 'new_assignment')),
  quarters int not null check (quarters > 0),
  start_idx smallint check (start_idx between 1 and 6236),
  end_idx smallint check (end_idx between 1 and 6236),
  note text check (char_length(note) <= 1000),
  fulfills_id uuid references public.student_work (id),
  voided_at timestamptz,
  voided_by uuid,
  void_reason text check (char_length(void_reason) between 3 and 500),
  client_op_id uuid,
  import_job_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check ((start_idx is null) = (end_idx is null)),
  check (start_idx is null or start_idx <= end_idx),
  check ((voided_at is null) = (void_reason is null)),
  check (fulfills_id is null or kind = 'new_memorization')
);
create unique index student_work_op on public.student_work (created_by, client_op_id) where client_op_id is not null;
create index student_work_student_idx on public.student_work (student_id, work_date) where voided_at is null;
create index student_work_circle_day_idx on public.student_work (circle_id, work_date);
create index student_work_center_idx on public.student_work (center_id, work_date);
create trigger trg_stamp before insert or update on public.student_work
  for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.student_work
  for each row execute function private.audit_row();

-- ما لا يتغير بعد الإنشاء: الطالب والحلقة والمركز والنوع وتاريخ العمل ومن أدخل
create function private.student_work_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.student_id <> old.student_id or new.circle_id <> old.circle_id or new.center_id <> old.center_id
     or new.kind <> old.kind or new.work_date <> old.work_date or new.entered_by <> old.entered_by
     or new.fulfills_id is distinct from old.fulfills_id then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_core_fields_are_immutable'));
  end if;
  return new;
end
$$;
create trigger trg_student_work_immutable before update on public.student_work
  for each row execute function private.student_work_immutable();

-- سجل التعديلات: القيمة السابقة والجديدة وهوية المعدِّل ووقته (تدقيق التعديل في خطة v2). المنفِّذ: trigger بعد التحديث.
create table public.student_work_revisions (
  id bigint generated always as identity primary key,
  work_id uuid not null references public.student_work (id),
  student_id uuid not null,
  center_id uuid not null,
  action text not null check (action in ('update', 'void')),
  old_values jsonb not null,
  new_values jsonb not null,
  reason text,
  revised_by uuid,
  revised_at timestamptz not null default now()
);
create index student_work_revisions_work_idx on public.student_work_revisions (work_id);

create function private.student_work_revise() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_old jsonb := jsonb_build_object('quarters', old.quarters, 'start_idx', old.start_idx, 'end_idx', old.end_idx,
                                    'note', old.note, 'voided_at', old.voided_at);
  v_new jsonb := jsonb_build_object('quarters', new.quarters, 'start_idx', new.start_idx, 'end_idx', new.end_idx,
                                    'note', new.note, 'voided_at', new.voided_at);
begin
  if v_old = v_new then
    return new;
  end if;
  insert into public.student_work_revisions (work_id, student_id, center_id, action, old_values, new_values, reason, revised_by)
  values (new.id, new.student_id, new.center_id, case when new.voided_at is not null and old.voided_at is null then 'void' else 'update' end,
          v_old, v_new, new.void_reason, (select auth.uid()));
  return new;
end
$$;
create trigger trg_student_work_revise after update on public.student_work
  for each row execute function private.student_work_revise();

-- ---------------------------------------------------------------- إغلاق الأيام (إداري، غير إلزامي)
create table public.day_closures (
  id uuid primary key default gen_random_uuid(),
  center_id uuid not null references public.centers (id),
  circle_id uuid references public.circles (id),
  work_date date not null,
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  closed_by uuid,
  closed_at timestamptz not null default now(),
  reopened_at timestamptz,
  reopened_by uuid,
  reopen_reason text check (char_length(reopen_reason) between 3 and 500),
  check ((reopened_at is null) = (reopen_reason is null))
);
create unique index day_closures_center_active on public.day_closures (center_id, work_date) where circle_id is null and reopened_at is null;
create unique index day_closures_circle_active on public.day_closures (circle_id, work_date) where circle_id is not null and reopened_at is null;
create trigger trg_audit after insert or update or delete on public.day_closures
  for each row execute function private.audit_row();

create function private.is_day_closed(p_center uuid, p_circle uuid, p_date date) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.day_closures d
    where d.center_id = p_center and d.work_date = p_date and d.reopened_at is null
      and (d.circle_id is null or d.circle_id = p_circle))
$$;

-- ---------------------------------------------------------------- التقدم التراكمي وإتمام الجزء
-- يُشتق من السجلات غير الملغاة (recompute_student_progress). المقدار بالأرباع. حد الجزء: centers.settings.juz_quarters (80 = 20 صفحة).
create table public.student_progress (
  student_id uuid primary key references public.students (id),
  center_id uuid not null references public.centers (id),
  start_juz smallint not null default 1 check (start_juz between 1 and 30),
  total_new_quarters int not null default 0,
  total_review_quarters int not null default 0,
  current_juz smallint not null default 1,
  quarters_in_current_juz int not null default 0,
  juz_limit_quarters int not null default 80,
  juz_completion_pending boolean not null default false,
  last_work_date date,
  recomputed_at timestamptz not null default now()
);
create index student_progress_center_idx on public.student_progress (center_id);

create table public.student_juz_completions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  center_id uuid not null references public.centers (id),
  juz smallint not null check (juz between 1 and 30),
  at_total_quarters int not null check (at_total_quarters >= 0),
  carry_quarters int not null default 0 check (carry_quarters >= 0),
  confirmed_by uuid not null,
  confirmed_at timestamptz not null default now(),
  inconsistent boolean not null default false,
  unique (student_id, juz)
);
create trigger trg_audit after insert or update or delete on public.student_juz_completions
  for each row execute function private.audit_row();

-- إعادة بناء التقدم من الصفر (حتمية). الحد يُقرأ من إعداد المركز.
create function private.recompute_student_progress(p_student uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  v_limit int;
  v_start smallint;
  v_total_new int;
  v_total_rev int;
  v_last date;
  v_k int;
  v_last_at int;
  v_last_carry int;
  v_in_juz int;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  v_limit := coalesce((select (settings ->> 'juz_quarters')::int from public.centers where id = s.home_center_id), 80);
  if v_limit is null or v_limit < 1 then v_limit := 80; end if;
  select coalesce(start_juz, 1) into v_start from public.student_progress where student_id = p_student;
  v_start := coalesce(v_start, 1);

  select coalesce(sum(quarters) filter (where kind = 'new_memorization'), 0),
         coalesce(sum(quarters) filter (where kind = 'review'), 0),
         max(work_date) filter (where kind in ('new_memorization', 'review'))
    into v_total_new, v_total_rev, v_last
  from public.student_work where student_id = p_student and voided_at is null;

  select count(*), max(at_total_quarters), 0 into v_k, v_last_at, v_last_carry from public.student_juz_completions where student_id = p_student;
  if v_k > 0 then
    select c.at_total_quarters, c.carry_quarters into v_last_at, v_last_carry
    from public.student_juz_completions c where c.student_id = p_student order by c.juz desc limit 1;
    v_in_juz := v_last_carry + greatest(v_total_new - v_last_at, 0);
  else
    v_in_juz := v_total_new;
  end if;

  -- إتمام سُجِّل عند رصيد أعلى من الرصيد الحالي (بسبب إلغاء أو تعديل): يُوسم للمراجعة ولا يُحذف
  update public.student_juz_completions set inconsistent = (at_total_quarters > v_total_new) where student_id = p_student;

  insert into public.student_progress as sp (student_id, center_id, start_juz, total_new_quarters, total_review_quarters, current_juz,
                                             quarters_in_current_juz, juz_limit_quarters, juz_completion_pending, last_work_date, recomputed_at)
  values (p_student, s.home_center_id, v_start, v_total_new, v_total_rev, least(v_start + v_k, 30), v_in_juz, v_limit, v_in_juz >= v_limit, v_last, now())
  on conflict (student_id) do update set
    center_id = excluded.center_id, total_new_quarters = excluded.total_new_quarters,
    total_review_quarters = excluded.total_review_quarters, current_juz = excluded.current_juz,
    quarters_in_current_juz = excluded.quarters_in_current_juz, juz_limit_quarters = excluded.juz_limit_quarters,
    juz_completion_pending = excluded.juz_completion_pending, last_work_date = excluded.last_work_date, recomputed_at = excluded.recomputed_at;
end
$$;

create function private.trg_recompute_progress() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.recompute_student_progress(new.student_id);
  return new;
end
$$;
create trigger trg_recompute_progress after insert or update on public.student_work
  for each row execute function private.trg_recompute_progress();

-- ---------------------------------------------------------------- RLS والقراءة
alter table public.circle_schedule_slots enable row level security;
alter table public.circle_cancellations enable row level security;
alter table public.teacher_attendance enable row level security;
alter table public.student_work enable row level security;
alter table public.student_work_revisions enable row level security;
alter table public.day_closures enable row level security;
alter table public.student_progress enable row level security;
alter table public.student_juz_completions enable row level security;
alter table public.circle_schedule_slots force row level security;
alter table public.circle_cancellations force row level security;
alter table public.teacher_attendance force row level security;
alter table public.student_work force row level security;
alter table public.student_work_revisions force row level security;
alter table public.day_closures force row level security;
alter table public.student_progress force row level security;
alter table public.student_juz_completions force row level security;

create policy circle_schedule_slots_select on public.circle_schedule_slots for select to authenticated
  using (private.has_circle_perm('circles.read', circle_id));
create policy circle_cancellations_select on public.circle_cancellations for select to authenticated
  using (private.has_circle_perm('circles.read', circle_id));

-- حضور المعلم: صاحبه، أو من يملك قراءته على مركزه
create policy teacher_attendance_select on public.teacher_attendance for select to authenticated
  using (private.current_user_active() and (
    user_id = (select auth.uid()) or private.has_permission('teacher_attendance.read', center_id)));

create policy student_work_select on public.student_work for select to authenticated
  using (private.has_student_perm('recitation.read', student_id));
create policy student_work_revisions_select on public.student_work_revisions for select to authenticated
  using (private.has_student_perm('recitation.read', student_id));
create policy student_progress_select on public.student_progress for select to authenticated
  using (private.has_student_perm('recitation.read', student_id));
create policy student_juz_completions_select on public.student_juz_completions for select to authenticated
  using (private.has_student_perm('recitation.read', student_id));

-- الإغلاق يعرفه كل من له مركز (المعلم يحتاج أن يعرف أن يومه أُغلق)
create function private.is_my_center(p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (
    exists (select 1 from private.user_center_ids((select auth.uid())) c where c = p_center)
    or private.has_permission('work.close_day', p_center))
$$;
revoke all on function private.is_my_center(uuid) from public, anon;
grant execute on function private.is_my_center(uuid) to authenticated;

create policy day_closures_select on public.day_closures for select to authenticated
  using (private.is_my_center(center_id));

grant select on public.circle_schedule_slots, public.circle_cancellations, public.teacher_attendance, public.student_work,
  public.student_work_revisions, public.day_closures, public.student_progress, public.student_juz_completions to authenticated;

revoke all on function
  private.center_today(uuid), private.teacher_due_circles(uuid, date), private.student_work_immutable(),
  private.student_work_revise(), private.is_day_closed(uuid, uuid, date), private.recompute_student_progress(uuid),
  private.trg_recompute_progress()
  from public, anon, authenticated;
