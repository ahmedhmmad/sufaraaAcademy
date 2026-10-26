-- 10: الهيكل الإداري (المرحلة 2): الحلقات، والدورات، والطلاب، وأولياء الأمور، والتسجيل (spec/02 §2)

create table public.circles (
  id uuid primary key default gen_random_uuid(),
  center_id uuid not null references public.centers (id),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  type text not null check (type in ('hifz', 'course')),
  gender text not null default 'mixed' check (gender in ('m', 'f', 'mixed')),
  level text check (char_length(level) <= 60),
  schedule jsonb not null default '{}'::jsonb,
  capacity int check (capacity is null or capacity between 1 and 500),
  active boolean not null default true,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (center_id, name)
);
create index circles_center_idx on public.circles (center_id) where active;
create trigger trg_stamp before insert or update on public.circles
  for each row execute function private.stamp();
-- نوع الحلقة والمركز لا يتغيران بعد الإنشاء (التسجيلات والسجلات مرتبطة بهما)
create function private.circles_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.center_id <> old.center_id or new.type <> old.type then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_center_and_type_are_immutable'));
  end if;
  return new;
end
$$;
create trigger trg_circles_immutable before update on public.circles
  for each row execute function private.circles_immutable();

create table public.circle_teachers (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id),
  user_id uuid not null references public.profiles (id),
  kind text not null check (kind in ('main', 'assistant')),
  valid_from date not null default current_date,
  valid_to date,
  created_at timestamptz not null default now(),
  created_by uuid,
  check (valid_to is null or valid_to >= valid_from)
);
-- معلم رئيسي نشط واحد على الأكثر لكل حلقة، ولا تكرار لنفس المعلم
create unique index circle_teachers_one_main on public.circle_teachers (circle_id) where kind = 'main' and valid_to is null;
create unique index circle_teachers_one_active on public.circle_teachers (circle_id, user_id) where valid_to is null;
create index circle_teachers_user_idx on public.circle_teachers (user_id) where valid_to is null;

-- المعلم يجب أن يكون عضواً `teacher` نشطاً في مركز الحلقة
create function private.circle_teachers_check() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.circles c
    join public.center_memberships m on m.center_id = c.center_id and m.user_id = new.user_id
      and m.role = 'teacher' and m.active
    where c.id = new.circle_id
  ) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'user_is_not_teacher_in_circle_center'));
  end if;
  return new;
end
$$;
create trigger trg_circle_teachers_check before insert on public.circle_teachers
  for each row execute function private.circle_teachers_check();

create table public.courses (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null unique references public.circles (id),
  title text not null check (char_length(btrim(title)) between 2 and 160),
  subject text check (char_length(subject) <= 60),
  start_date date,
  end_date date,
  syllabus text check (char_length(syllabus) <= 20000),
  pass_mark numeric(5, 2) not null default 60 check (pass_mark between 0 and 100),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (end_date is null or start_date is null or end_date >= start_date)
);
create trigger trg_stamp before insert or update on public.courses
  for each row execute function private.stamp();
create function private.courses_check() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if not exists (select 1 from public.circles c where c.id = new.circle_id and c.type = 'course') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_requires_course_circle'));
  end if;
  return new;
end
$$;
create trigger trg_courses_check before insert or update of circle_id on public.courses
  for each row execute function private.courses_check();

create table public.students (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null unique references public.profiles (id),
  home_center_id uuid not null references public.centers (id),
  joined_at date not null default current_date,
  status text not null default 'active' check (status in ('active', 'suspended', 'left', 'graduated')),
  left_at date,
  initial_level text check (char_length(initial_level) <= 120),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check ((status = 'left') = (left_at is not null))
);
create index students_center_idx on public.students (home_center_id);
create trigger trg_stamp before insert or update on public.students
  for each row execute function private.stamp();
create function private.students_check() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if not exists (select 1 from public.profiles p where p.id = new.profile_id and p.account_kind = 'student') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'profile_is_not_a_student_account'));
  end if;
  return new;
end
$$;
create trigger trg_students_check before insert on public.students
  for each row execute function private.students_check();

create table public.guardian_students (
  guardian_id uuid not null references public.profiles (id),
  student_id uuid not null references public.students (id),
  relation text not null default 'other' check (relation in ('father', 'mother', 'other')),
  is_primary boolean not null default false,
  created_at timestamptz not null default now(),
  created_by uuid,
  primary key (guardian_id, student_id)
);
create unique index guardian_students_one_primary on public.guardian_students (student_id) where is_primary;
create index guardian_students_student_idx on public.guardian_students (student_id);

create table public.enrollments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  start_date date not null default current_date,
  end_date date,
  status text not null default 'active' check (status in ('active', 'ended', 'transferred')),
  client_op_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (end_date is null or end_date >= start_date),
  check ((status = 'active') = (end_date is null))
);
create unique index enrollments_one_active on public.enrollments (student_id, circle_id) where status = 'active';
create unique index enrollments_client_op on public.enrollments (created_by, client_op_id) where client_op_id is not null;
create index enrollments_circle_idx on public.enrollments (circle_id) where status = 'active';
create index enrollments_student_idx on public.enrollments (student_id);
create trigger trg_stamp before insert or update on public.enrollments
  for each row execute function private.stamp();

-- مركز التسجيل = مركز الحلقة، دائماً. وتسجيل طالب في مركز غير مركزه الأساسي يتطلب صلاحية
-- enrollments.cross_center على مركز الحلقة (المصفوفة المعتمدة؛ D3 ما زال مفتوحاً للتأكيد)
create function private.enrollments_check() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  s public.students;
begin
  select * into c from public.circles where id = new.circle_id;
  select * into s from public.students where id = new.student_id;
  new.center_id := c.center_id;
  if tg_op = 'INSERT' then
    if not c.active then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_not_active'));
    end if;
    if s.status <> 'active' then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_is_not_active'));
    end if;
    if s.home_center_id <> c.center_id and not private.has_permission('enrollments.cross_center', c.center_id) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'cross_center_enrollment', 'permission', 'enrollments.cross_center'));
    end if;
    if c.gender <> 'mixed' then
      perform 1 from public.profiles p where p.id = s.profile_id and p.gender is not null and p.gender <> c.gender;
      if found then
        perform private.raise_error('invalid_state', jsonb_build_object('reason', 'gender_mismatch'));
      end if;
    end if;
    if c.capacity is not null
       and (select count(*) from public.enrollments e where e.circle_id = c.id and e.status = 'active') >= c.capacity then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_full'));
    end if;
  else
    if new.student_id <> old.student_id or new.circle_id <> old.circle_id then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_identity_is_immutable'));
    end if;
  end if;
  return new;
end
$$;
create trigger trg_enrollments_check before insert or update on public.enrollments
  for each row execute function private.enrollments_check();

-- التدقيق
create trigger trg_audit after insert or update or delete on public.circles
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.circle_teachers
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.courses
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.students
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.guardian_students
  for each row execute function private.audit_row();
create trigger trg_audit after insert or update or delete on public.enrollments
  for each row execute function private.audit_row();

-- RLS مفعّل ومفروض من اللحظة الأولى (السياسات في الترحيل التالي؛ بدونها لا يرى أحد شيئاً)
alter table public.circles enable row level security;
alter table public.circle_teachers enable row level security;
alter table public.courses enable row level security;
alter table public.students enable row level security;
alter table public.guardian_students enable row level security;
alter table public.enrollments enable row level security;
alter table public.circles force row level security;
alter table public.circle_teachers force row level security;
alter table public.courses force row level security;
alter table public.students force row level security;
alter table public.guardian_students force row level security;
alter table public.enrollments force row level security;

-- دوال الـ trigger: تُسحب منها صلاحية EXECUTE صراحةً (PUBLIC يملكها افتراضياً في PostgreSQL، ولا يزيلها
-- ALTER DEFAULT PRIVILEGES داخل مخطط). اختبار 01_rls_coverage يفشل إن بقيت أي دالة قابلة للتنفيذ من anon.
revoke all on function
  private.circles_immutable(), private.circle_teachers_check(), private.courses_check(),
  private.students_check(), private.enrollments_check()
  from public, anon, authenticated;
