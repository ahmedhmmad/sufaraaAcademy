-- D277 (spec/114): المعلم يحدّث بياناته بنفسه، ولا يدخل الموقع حتى يؤكدها (الجوال والواتساب إلزاميان)، وسيرة ذاتية اختيارية.
-- القفل في هذه المرحلة على الموقع وحده: me().teacher_profile_pending تقرؤه بوابة الويب، ولا تُمس صلاحيات الكتابة
-- (has_permission) حتى لا يُرفض ما سجّله تطبيق الجوال دون اتصال. قفل التطبيق في المرحلة الثانية.

alter table public.staff_details
  add column self_confirmed_at timestamptz,
  add column cv_key text check (cv_key ~ '^[0-9a-f-]{36}\.(pdf|doc|docx|png|jpg|jpeg|webp)$'),
  add column cv_name text check (char_length(cv_name) <= 200),
  add column cv_size int check (cv_size > 0),
  add column cv_uploaded_at timestamptz;
comment on column public.staff_details.self_confirmed_at is 'D277: آخر مرة حدّث فيها صاحب الحساب بياناته أو أكدها بنفسه';

-- ---------------------------------------------------------------- هل بيانات المعلم ناقصة؟
create function private.teacher_profile_pending() returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.center_memberships m
                 where m.user_id = (select auth.uid()) and m.active and m.role = 'teacher')
     and not exists (
       select 1 from public.staff_details d join public.profiles p on p.id = d.user_id
       where d.user_id = (select auth.uid()) and d.self_confirmed_at is not null
         and p.phone is not null and d.whatsapp ~ '^\+[1-9][0-9]{6,14}$')
$$;

-- كما في 20261123000701 مع إضافة teacher_profile_pending
create or replace function public.me() returns jsonb
language sql stable security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'profile', (
      select jsonb_build_object(
        'id', p.id, 'full_name', p.full_name, 'username', p.username, 'phone', p.phone,
        'email', p.email, 'gender', p.gender, 'active', p.active,
        'must_change_password', p.must_change_password)
      from public.profiles p where p.id = (select auth.uid())),
    'global_roles', coalesce((
      select jsonb_agg(ur.role order by ur.role)
      from public.user_global_roles ur where ur.user_id = (select auth.uid())), '[]'::jsonb),
    'memberships', coalesce((
      select jsonb_agg(jsonb_build_object('center_id', m.center_id, 'role', m.role))
      from public.center_memberships m where m.user_id = (select auth.uid()) and m.active), '[]'::jsonb),
    'effective_permissions', private.my_effective_permissions(),
    'mfa_required', private.mfa_enforced()
      and exists (select 1 from public.user_global_roles ur where ur.user_id = (select auth.uid())),
    'aal', (select auth.jwt() ->> 'aal'),
    'teacher_profile_pending', private.teacher_profile_pending()
  ) || private.screen_rules_of((select auth.uid()))
$$;

-- ---------------------------------------------------------------- حفظ بياناتي (لصاحب الحساب وحده)
-- لا تُمس الحقول الإدارية: المكافأة والدوام والإجازات والأدوار الوظيفية وتوثيق المستوى، ولا رقم الهوية.
create function private.save_my_staff_details(
  p_full_name text, p_phone text, p_whatsapp text, p_birth_date date, p_marital_status text, p_residence text,
  p_qualification text, p_specialization text, p_quran_memorized_parts int, p_quran_mastered_parts int,
  p_full_quran_mastered boolean, p_tajweed_courses jsonb, p_quran_ijazat jsonb
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_name text := btrim(coalesce(p_full_name, ''));
  v_phone text := btrim(coalesce(p_phone, ''));
  v_wa text := btrim(coalesce(p_whatsapp, ''));
  v_constraint text;
begin
  if v_me is null or not private.actor_ok(v_me)
     or not exists (select 1 from public.profiles where id = v_me and account_kind = 'staff') then
    perform private.raise_error('forbidden');
  end if;
  if char_length(v_name) not between 2 and 120 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name'), 'reason', 'profile_name_invalid'));
  end if;
  if v_phone = '' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('phone'), 'reason', 'profile_phone_required'));
  elsif v_phone !~ '^\+[1-9][0-9]{6,14}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('phone'), 'reason', 'profile_phone_invalid'));
  end if;
  if v_wa = '' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('whatsapp'), 'reason', 'profile_whatsapp_required'));
  elsif v_wa !~ '^\+[1-9][0-9]{6,14}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('whatsapp'), 'reason', 'profile_whatsapp_invalid'));
  end if;
  if p_birth_date is not null and (p_birth_date < date '1920-01-01' or p_birth_date >= current_date) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('birth_date'), 'reason', 'profile_birth_date_invalid'));
  end if;
  if p_quran_memorized_parts not between 0 and 30 or p_quran_mastered_parts not between 0 and 30 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quran_memorized_parts', 'quran_mastered_parts'), 'reason', 'profile_parts_invalid'));
  end if;
  if octet_length(coalesce(p_tajweed_courses, '[]')::text) > 40000 or octet_length(coalesce(p_quran_ijazat, '[]')::text) > 40000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('tajweed_courses', 'quran_ijazat'), 'reason', 'profile_text_too_long'));
  end if;

  begin
    update public.profiles set full_name = v_name, phone = v_phone, birth_date = p_birth_date where id = v_me;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('field', 'phone', 'reason', 'profile_phone_taken'));
  end;

  begin
    insert into public.staff_details (user_id, whatsapp, marital_status, residence, qualification, specialization,
      quran_memorized_parts, quran_mastered_parts, full_quran_mastered, tajweed_courses, quran_ijazat, self_confirmed_at)
    values (v_me, v_wa, nullif(btrim(p_marital_status), ''), nullif(btrim(p_residence), ''), nullif(btrim(p_qualification), ''),
      nullif(btrim(p_specialization), ''), p_quran_memorized_parts, p_quran_mastered_parts, coalesce(p_full_quran_mastered, false),
      coalesce(p_tajweed_courses, '[]'::jsonb), coalesce(p_quran_ijazat, '[]'::jsonb), now())
    on conflict (user_id) do update set
      whatsapp = excluded.whatsapp, marital_status = excluded.marital_status, residence = excluded.residence,
      qualification = excluded.qualification, specialization = excluded.specialization,
      quran_memorized_parts = excluded.quran_memorized_parts, quran_mastered_parts = excluded.quran_mastered_parts,
      full_quran_mastered = excluded.full_quran_mastered, tajweed_courses = excluded.tajweed_courses,
      quran_ijazat = excluded.quran_ijazat, self_confirmed_at = excluded.self_confirmed_at;
  exception when check_violation then
    get stacked diagnostics v_constraint = constraint_name;
    perform private.raise_error('validation_failed', jsonb_build_object('fields',
      jsonb_build_array(regexp_replace(v_constraint, '^staff_details_(.*)_check\d*$', '\1'))));
  end;
  return jsonb_build_object('saved', true);
end
$$;

create function public.save_my_staff_details(
  p_full_name text, p_phone text, p_whatsapp text, p_birth_date date default null, p_marital_status text default null,
  p_residence text default null, p_qualification text default null, p_specialization text default null,
  p_quran_memorized_parts int default null, p_quran_mastered_parts int default null, p_full_quran_mastered boolean default false,
  p_tajweed_courses jsonb default '[]'::jsonb, p_quran_ijazat jsonb default '[]'::jsonb
) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.save_my_staff_details(p_full_name, p_phone, p_whatsapp, p_birth_date, p_marital_status, p_residence, p_qualification,
  p_specialization, p_quran_memorized_parts, p_quran_mastered_parts, p_full_quran_mastered, p_tajweed_courses, p_quran_ijazat) $$;

-- ---------------------------------------------------------------- السيرة الذاتية (الملف على قرص الخادم، والمفتاح لا يخرج للمتصفح)
-- القراءة بصلاحية بيانات العضو نفسها: صاحبها، ومن يقرأ طاقم مركزه أو قسمه
create function private.get_staff_cv(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (p_user = (select auth.uid())
          or private.has_permission('staff.read', null)
          or private.dept_staff_access(p_user, 'staff.read')
          or exists (select 1 from public.center_memberships m
                     where m.user_id = p_user and m.active and private.has_permission('staff.read', m.center_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.read'));
  end if;
  return (select jsonb_build_object('name', d.cv_name, 'size', d.cv_size, 'uploaded_at', d.cv_uploaded_at)
          from public.staff_details d where d.user_id = p_user and d.cv_key is not null);
end
$$;
create function public.get_staff_cv(p_user uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_staff_cv(p_user) $$;

-- الكتابة وقراءة المفتاح من خادم التطبيق وحده (service_role): لو قُبل المفتاح من المتصفح لأمكن قراءة ملف غيره
create function private.set_staff_cv(p_user uuid, p_key text, p_name text, p_size int) returns text
language plpgsql security definer set search_path = ''
as $$
declare v_old text;
begin
  if not private.actor_ok(p_user) or not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then
    perform private.raise_error('forbidden');
  end if;
  perform private.act_as(p_user);
  insert into public.staff_details (user_id) values (p_user) on conflict (user_id) do nothing;
  select cv_key into v_old from public.staff_details where user_id = p_user for update;
  update public.staff_details set cv_key = p_key,
    cv_name = case when p_key is null then null else left(p_name, 200) end,
    cv_size = case when p_key is null then null else p_size end,
    cv_uploaded_at = case when p_key is null then null else now() end
  where user_id = p_user;
  return v_old;
end
$$;
create function public.admin_set_staff_cv(p_user uuid, p_key text, p_name text, p_size int) returns text
language sql volatile security invoker set search_path = '' as $$ select private.set_staff_cv(p_user, p_key, p_name, p_size) $$;

create function private.staff_cv_key(p_user uuid) returns text
language sql stable security definer set search_path = '' as $$ select cv_key from public.staff_details where user_id = p_user $$;
create function public.admin_staff_cv_key(p_user uuid) returns text
language sql stable security invoker set search_path = '' as $$ select private.staff_cv_key(p_user) $$;

revoke all on function private.teacher_profile_pending(),
  private.save_my_staff_details(text, text, text, date, text, text, text, text, int, int, boolean, jsonb, jsonb),
  public.save_my_staff_details(text, text, text, date, text, text, text, text, int, int, boolean, jsonb, jsonb),
  private.get_staff_cv(uuid), public.get_staff_cv(uuid), private.set_staff_cv(uuid, text, text, int), public.admin_set_staff_cv(uuid, text, text, int),
  private.staff_cv_key(uuid), public.admin_staff_cv_key(uuid) from public, anon, authenticated;
grant execute on function private.teacher_profile_pending(),
  private.save_my_staff_details(text, text, text, date, text, text, text, text, int, int, boolean, jsonb, jsonb),
  public.save_my_staff_details(text, text, text, date, text, text, text, text, int, int, boolean, jsonb, jsonb),
  private.get_staff_cv(uuid), public.get_staff_cv(uuid) to authenticated;
grant execute on function private.set_staff_cv(uuid, text, text, int), public.admin_set_staff_cv(uuid, text, text, int),
  private.staff_cv_key(uuid), public.admin_staff_cv_key(uuid) to service_role;
