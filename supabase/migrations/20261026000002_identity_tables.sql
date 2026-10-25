-- 02: جداول الهوية والصلاحيات (spec/02 §1، الخطة 3.1)
-- ملاحظة تصميم: profiles.id يساوي auth.users.id **بلا مفتاح أجنبي**، لأن إخفاء الهوية
-- (spec/08 §2.1) يحذف مستخدم Auth ويُبقي الـ profile مجهولاً. التطابق تضمنه
-- Admin API ومهمة المصالحة (private.admin_intents).

create table public.centers (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 120),
  code text not null check (code ~ '^[A-Z0-9_-]{2,16}$'),
  country_code char(2) not null check (country_code ~ '^[A-Z]{2}$'),
  currency char(3) not null check (currency ~ '^[A-Z]{3}$'),
  timezone text not null default 'UTC',
  address text,
  phone text,
  active boolean not null default true,
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (name),
  unique (code)
);
create trigger trg_stamp before insert or update on public.centers
  for each row execute function private.stamp();

create table public.profiles (
  id uuid primary key,
  full_name text not null check (char_length(full_name) between 2 and 120),
  -- نوع الحساب الأساسي: تحتاجه قواعد إعادة التعيين (spec/11 §4). الموظف الذي هو ولي أمر = staff.
  account_kind text not null default 'staff' check (account_kind in ('staff', 'student', 'guardian')),
  username extensions.citext unique check (username ~ '^[a-z0-9._]{4,30}$' and username !~ '^tel[.]'),
  phone text check (phone ~ '^\+[1-9][0-9]{6,14}$'),
  email extensions.citext,
  gender char(1) check (gender in ('m', 'f')),
  birth_date date,
  national_id_enc bytea,
  national_id_last4 text check (national_id_last4 ~ '^[0-9A-Za-z]{1,4}$'),
  photo_path text,
  active boolean not null default true,
  must_change_password boolean not null default false,
  archived_at timestamptz,
  pseudonymized_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (username is not null or phone is not null or email is not null or pseudonymized_at is not null)
);
create unique index profiles_phone_key on public.profiles (phone) where phone is not null;
create unique index profiles_email_key on public.profiles (email) where email is not null;
create trigger trg_stamp before insert or update on public.profiles
  for each row execute function private.stamp();

create table public.user_global_roles (
  user_id uuid not null references public.profiles (id),
  role text not null check (role in (
    'admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant')),
  granted_by uuid,
  granted_at timestamptz not null default now(),
  primary key (user_id, role)
);

create table public.center_memberships (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id),
  center_id uuid not null references public.centers (id),
  role text not null check (role in ('center_supervisor', 'teacher', 'staff')),
  active boolean not null default true,
  valid_from date not null default current_date,
  valid_to date,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (valid_to is null or valid_to >= valid_from)
);
create unique index center_memberships_active_key
  on public.center_memberships (user_id, center_id, role) where active;
create index center_memberships_center_role_idx on public.center_memberships (center_id, role);
create index center_memberships_user_idx on public.center_memberships (user_id) where active;
create trigger trg_stamp before insert or update on public.center_memberships
  for each row execute function private.stamp();

-- كتالوج الصلاحيات ثابت، ويُملأ من docs/spec/permissions.yaml بسكربت التوليد
create table public.permissions (
  code text primary key,
  module text not null,
  sensitive boolean not null default false
);

-- scope: global=G، center=C، circle=O، self=S، children=K
-- qualifier: نوع الحلقة (h=hifz، c=course). condition: شرط نصي تفرضه سياسة الوحدة.
-- requires_setting: مفتاح في centers.settings يجب أن يكون 'true' (مثل C* في D4).
create table public.role_permissions (
  role text not null check (role in (
    'admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant',
    'center_supervisor', 'teacher', 'student', 'guardian')),
  permission text not null references public.permissions (code),
  scope text not null check (scope in ('global', 'center', 'circle', 'self', 'children')),
  qualifier text check (qualifier in ('hifz', 'course')),
  condition text,
  requires_setting text,
  primary key (role, permission)
);

create table public.user_permission_grants (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id),
  permission text not null references public.permissions (code),
  center_id uuid references public.centers (id),
  granted_by uuid not null,
  reason text not null check (char_length(reason) >= 3),
  expires_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);
create index user_permission_grants_user_idx on public.user_permission_grants (user_id)
  where revoked_at is null;

create table public.devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id),
  platform text not null check (platform in ('android', 'ios', 'web')),
  app_version text,
  public_key bytea not null unique,
  fcm_token text,
  last_seen_at timestamptz,
  pending_ops_reported int not null default 0,
  oldest_pending_at timestamptz,
  revoked_at timestamptz,
  revoke_reason text,
  created_at timestamptz not null default now()
);
create index devices_user_idx on public.devices (user_id);

create table public.consents (
  id uuid primary key default gen_random_uuid(),
  subject_id uuid not null references public.profiles (id),
  type text not null check (type in ('data_processing', 'photos', 'messaging')),
  version text not null,
  given_by uuid not null references public.profiles (id),
  given_at timestamptz not null default now(),
  withdrawn_at timestamptz
);
create index consents_subject_idx on public.consents (subject_id);
