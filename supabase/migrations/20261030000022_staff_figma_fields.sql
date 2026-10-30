-- حقول تصميم Figma للطاقم (المعلمون والطاقم، صفحة الإضافة والتعديل).
-- الأدوار الوظيفية هنا (job_roles) وصف للعمل فقط، ولا تمنح أي صلاحية: الصلاحيات تبقى في center_memberships وuser_global_roles.
-- الراتب والمكافأة خارج هذا التغيير (المرحلة 3: المالية)، والحقل القديم monthly_reward يبقى كما هو.

alter table public.staff_details
  add column whatsapp text check (char_length(whatsapp) <= 30),
  add column specialization text check (char_length(specialization) <= 200),
  add column work_start time,
  add column work_end time,
  add column annual_leave_days int check (annual_leave_days between 0 and 366),
  add column used_leave_days int check (used_leave_days between 0 and 366),
  add column quran_memorized_parts int check (quran_memorized_parts between 0 and 30),
  add column quran_mastered_parts int check (quran_mastered_parts between 0 and 30),
  add column full_quran_mastered boolean not null default false,
  add column quran_level_notes text check (char_length(quran_level_notes) <= 2000),
  add column quran_level_updated_at date,
  add column tajweed_courses jsonb not null default '[]'::jsonb check (jsonb_typeof(tajweed_courses) = 'array'),
  add column quran_ijazat jsonb not null default '[]'::jsonb check (jsonb_typeof(quran_ijazat) = 'array'),
  add column job_roles text[] not null default '{}'
    check (job_roles <@ array['memorizer', 'teacher', 'assistant', 'supervisor', 'administrator', 'employee']::text[]);

-- قراءة: تُضاف الحقول الجديدة إلى الرد مع بقاء الحقول القديمة كما هي
create or replace function private.get_staff_details(p_user uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.staff_details;
  v_full boolean;
begin
  if not (p_user = (select auth.uid())
          or exists (select 1 from public.center_memberships m where m.user_id = p_user and private.has_permission('staff.read', m.center_id))) then    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.read'));
  end if;
  select * into d from public.staff_details where user_id = p_user;
  if not found then return null; end if;
  v_full := exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'general_supervisor', 'secretary'));
  return jsonb_build_object(
    'national_id', case when d.national_id is null then null when v_full then d.national_id else repeat('*', greatest(char_length(d.national_id) - 4, 0)) || right(d.national_id, 4) end,
    'marital_status', d.marital_status, 'residence', d.residence, 'qualification', d.qualification, 'ijaza', d.ijaza,
    'memorized', d.memorized, 'is_muthbit', d.is_muthbit, 'monthly_reward', d.monthly_reward,
    'whatsapp', d.whatsapp, 'specialization', d.specialization,
    'work_start', to_char(d.work_start, 'HH24:MI'), 'work_end', to_char(d.work_end, 'HH24:MI'),
    'annual_leave_days', d.annual_leave_days, 'used_leave_days', d.used_leave_days,
    'quran_memorized_parts', d.quran_memorized_parts, 'quran_mastered_parts', d.quran_mastered_parts,
    'full_quran_mastered', d.full_quran_mastered, 'quran_level_notes', d.quran_level_notes,
    'quran_level_updated_at', d.quran_level_updated_at,
    'tajweed_courses', d.tajweed_courses, 'quran_ijazat', d.quran_ijazat, 'job_roles', to_jsonb(d.job_roles));
end
$$;

-- الكتابة: توقيع جديد يضيف الحقول، والقديم يُحذف لتفادي التعارض في الاستدعاء بالأسماء
drop function if exists public.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text);
drop function if exists private.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text);

create function private.set_staff_details(
  p_user uuid, p_full_name text, p_phone text, p_national_id text, p_marital_status text, p_residence text,
  p_qualification text, p_ijaza text, p_memorized text, p_is_muthbit boolean, p_monthly_reward text,
  p_birth_date date default null, p_whatsapp text default null, p_specialization text default null,
  p_work_start text default null, p_work_end text default null,
  p_annual_leave_days int default null, p_used_leave_days int default null,
  p_quran_memorized_parts int default null, p_quran_mastered_parts int default null,
  p_full_quran_mastered boolean default false, p_quran_level_notes text default null,
  p_quran_level_updated_at date default null, p_tajweed_courses jsonb default '[]'::jsonb,
  p_quran_ijazat jsonb default '[]'::jsonb, p_job_roles text[] default '{}'
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_ok boolean;
  v_phone text := case when p_phone is null then null when btrim(p_phone) = '' then null else btrim(p_phone) end;
begin
  if not exists (select 1 from public.profiles where id = p_user) then perform private.raise_error('not_found'); end if;
  v_ok := private.has_permission('staff.manage', null)
    or exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active and private.has_permission('staff.manage', m.center_id));
  if not v_ok then perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage')); end if;

  begin
    update public.profiles set
      full_name = coalesce(nullif(btrim(p_full_name), ''), full_name),
      phone = v_phone,
      birth_date = coalesce(p_birth_date, birth_date)
    where id = p_user;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name', 'phone')));
  end;

  begin
    insert into public.staff_details (user_id, national_id, marital_status, residence, qualification, ijaza, memorized, is_muthbit, monthly_reward,
      whatsapp, specialization, work_start, work_end, annual_leave_days, used_leave_days, quran_memorized_parts, quran_mastered_parts,
      full_quran_mastered, quran_level_notes, quran_level_updated_at, tajweed_courses, quran_ijazat, job_roles)
    values (p_user, nullif(btrim(p_national_id), ''), nullif(btrim(p_marital_status), ''), nullif(btrim(p_residence), ''),
            nullif(btrim(p_qualification), ''), nullif(btrim(p_ijaza), ''), nullif(btrim(p_memorized), ''), p_is_muthbit,
            nullif(btrim(p_monthly_reward), ''),
            nullif(btrim(p_whatsapp), ''), nullif(btrim(p_specialization), ''), nullif(p_work_start, '')::time, nullif(p_work_end, '')::time,
            p_annual_leave_days, p_used_leave_days, p_quran_memorized_parts, p_quran_mastered_parts,
            coalesce(p_full_quran_mastered, false), nullif(btrim(p_quran_level_notes), ''), p_quran_level_updated_at,
            coalesce(p_tajweed_courses, '[]'::jsonb), coalesce(p_quran_ijazat, '[]'::jsonb), coalesce(p_job_roles, '{}'))
    on conflict (user_id) do update set
      national_id = excluded.national_id, marital_status = excluded.marital_status, residence = excluded.residence,
      qualification = excluded.qualification, ijaza = excluded.ijaza, memorized = excluded.memorized,
      is_muthbit = excluded.is_muthbit, monthly_reward = excluded.monthly_reward,
      whatsapp = excluded.whatsapp, specialization = excluded.specialization, work_start = excluded.work_start, work_end = excluded.work_end,
      annual_leave_days = excluded.annual_leave_days, used_leave_days = excluded.used_leave_days,
      quran_memorized_parts = excluded.quran_memorized_parts, quran_mastered_parts = excluded.quran_mastered_parts,
      full_quran_mastered = excluded.full_quran_mastered, quran_level_notes = excluded.quran_level_notes,
      quran_level_updated_at = excluded.quran_level_updated_at, tajweed_courses = excluded.tajweed_courses,
      quran_ijazat = excluded.quran_ijazat, job_roles = excluded.job_roles;
  exception when check_violation or invalid_text_representation or datetime_field_overflow then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id', 'marital_status', 'residence', 'qualification', 'monthly_reward', 'work_start', 'work_end', 'quran_memorized_parts', 'quran_mastered_parts', 'annual_leave_days', 'used_leave_days', 'job_roles')));
  end;
  return jsonb_build_object('user_id', p_user, 'saved', true);
end
$$;

create function public.set_staff_details(
  p_user uuid, p_full_name text default null, p_phone text default null, p_national_id text default null, p_marital_status text default null,
  p_residence text default null, p_qualification text default null, p_ijaza text default null, p_memorized text default null,
  p_is_muthbit boolean default null, p_monthly_reward text default null,
  p_birth_date date default null, p_whatsapp text default null, p_specialization text default null,
  p_work_start text default null, p_work_end text default null,
  p_annual_leave_days int default null, p_used_leave_days int default null,
  p_quran_memorized_parts int default null, p_quran_mastered_parts int default null,
  p_full_quran_mastered boolean default false, p_quran_level_notes text default null,
  p_quran_level_updated_at date default null, p_tajweed_courses jsonb default '[]'::jsonb,
  p_quran_ijazat jsonb default '[]'::jsonb, p_job_roles text[] default '{}'
) returns jsonb language sql volatile security invoker set search_path = ''
as $$ select private.set_staff_details(p_user, p_full_name, p_phone, p_national_id, p_marital_status, p_residence, p_qualification, p_ijaza, p_memorized, p_is_muthbit, p_monthly_reward,
  p_birth_date, p_whatsapp, p_specialization, p_work_start, p_work_end, p_annual_leave_days, p_used_leave_days, p_quran_memorized_parts, p_quran_mastered_parts,
  p_full_quran_mastered, p_quran_level_notes, p_quran_level_updated_at, p_tajweed_courses, p_quran_ijazat, p_job_roles) $$;

revoke all on function private.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text, date, text, text, text, text, int, int, int, int, boolean, text, date, jsonb, jsonb, text[]) from public, anon;
grant execute on function private.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text, date, text, text, text, text, int, int, int, int, boolean, text, date, jsonb, jsonb, text[]) to authenticated;
revoke all on function public.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text, date, text, text, text, text, int, int, int, int, boolean, text, date, jsonb, jsonb, text[]) from public, anon;
grant execute on function public.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text, date, text, text, text, text, int, int, int, int, boolean, text, date, jsonb, jsonb, text[]) to authenticated;
