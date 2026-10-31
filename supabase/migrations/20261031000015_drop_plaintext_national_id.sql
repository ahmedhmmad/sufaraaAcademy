-- D82 الجزء ب، النشر الثاني: حذف أعمدة رقم الهوية النصية القديمة بعد تحويلها كلها إلى مشفرة (D29).
-- **يرفض التنفيذ كله إن بقي رقم واحد غير مشفر** (لا فقد بيانات): شغّل deploy/encrypt-national-ids.sh --apply أولاً.
-- تُعاد تعريف الدوال التي كانت تقرأ الأعمدة القديمة أو تكتبها (قبل الحذف، وإلا تعطلت)، وتُحذف دالتا التحويل.

do $$
declare n int;
begin
  select (select count(*) from public.staff_details where national_id is not null)
       + (select count(*) from public.student_details where national_id is not null) into n;
  if n > 0 then
    raise exception 'D82: % رقم هوية غير مشفر باقٍ. شغّل deploy/encrypt-national-ids.sh --apply ثم أعد النشر', n;
  end if;
end $$;

create or replace function private.get_staff_details(p_user uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.staff_details;
  v_full boolean;
  v_enc boolean;
  v_last4 text;
begin
  if not (p_user = (select auth.uid())
          or private.has_permission('staff.read', null)
          or exists (select 1 from public.center_memberships m
                     where m.user_id = p_user and m.active and private.has_permission('staff.read', m.center_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.read'));
  end if;
  select national_id_enc is not null, national_id_last4 into v_enc, v_last4 from public.profiles where id = p_user;
  select * into d from public.staff_details where user_id = p_user;
  if not found and not v_enc then return null; end if;
  v_full := private.can_see_full_staff_pii();
  return jsonb_build_object(
    'national_id', case when v_enc then '******' || coalesce(v_last4, '') end,
    'national_id_encrypted', v_enc,
    'pii', v_full,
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

create or replace function private.set_staff_details(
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
  v_actor uuid := (select auth.uid());
  v_ok boolean;
  v_phone text := case when p_phone is null then null when btrim(p_phone) = '' then null else btrim(p_phone) end;

begin
  if not exists (select 1 from public.profiles where id = p_user) then perform private.raise_error('not_found'); end if;
  v_ok := private.has_permission('staff.manage', null)
    or exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active and private.has_permission('staff.manage', m.center_id));
  if not v_ok then perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage')); end if;
  -- الرتبة (كما في admin_op_check): لا تعديل لمن رتبته مساوية أو أعلى، إلا المدير؛ وبيانات المستخدم نفسه مسموحة بصلاحيته
  if p_user <> v_actor and private.user_rank(v_actor) < 5 and private.user_rank(v_actor) <= private.user_rank(p_user) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage', 'reason', 'forbidden:rank'));
  end if;

  -- D82: رقم الهوية لا يُكتب هنا (مشفراً عبر PUT /api/v1/people/{id}/national-id)؛ p_national_id يُتجاهل

  begin
    update public.profiles set
      full_name = coalesce(nullif(btrim(p_full_name), ''), full_name),
      phone = v_phone,
      birth_date = coalesce(p_birth_date, birth_date)
    where id = p_user;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('field', 'phone'));
    when check_violation or not_null_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name', 'phone')));
  end;

  begin
    insert into public.staff_details (user_id, marital_status, residence, qualification, ijaza, memorized, is_muthbit, monthly_reward,
      whatsapp, specialization, work_start, work_end, annual_leave_days, used_leave_days, quran_memorized_parts, quran_mastered_parts,
      full_quran_mastered, quran_level_notes, quran_level_updated_at, tajweed_courses, quran_ijazat, job_roles)
    values (p_user, nullif(btrim(p_marital_status), ''), nullif(btrim(p_residence), ''),
            nullif(btrim(p_qualification), ''), nullif(btrim(p_ijaza), ''), nullif(btrim(p_memorized), ''), p_is_muthbit,
            nullif(btrim(p_monthly_reward), ''),
            nullif(btrim(p_whatsapp), ''), nullif(btrim(p_specialization), ''), nullif(p_work_start, '')::time, nullif(p_work_end, '')::time,
            p_annual_leave_days, p_used_leave_days, p_quran_memorized_parts, p_quran_mastered_parts,
            coalesce(p_full_quran_mastered, false), nullif(btrim(p_quran_level_notes), ''), p_quran_level_updated_at,
            coalesce(p_tajweed_courses, '[]'::jsonb), coalesce(p_quran_ijazat, '[]'::jsonb), coalesce(p_job_roles, '{}'))
    on conflict (user_id) do update set
      marital_status = excluded.marital_status, residence = excluded.residence,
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

create or replace function private.get_student_details(p_student uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.student_details;
  pr public.profiles;
  s public.students;
  v_pii boolean;
begin
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('students.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.read'));
  end if;
  v_pii := private.has_student_perm('students.read_pii', p_student);
  select * into pr from public.profiles where id = s.profile_id;
  select * into d from public.student_details where student_id = p_student;
  return jsonb_build_object(
    'full_name', pr.full_name, 'gender', pr.gender,
    'birth_date', case when v_pii then pr.birth_date else null end,
    'national_id', case when pr.national_id_enc is not null then '******' || coalesce(pr.national_id_last4, '') end,
    'national_id_encrypted', pr.national_id_enc is not null,
    'whatsapp', case when v_pii then d.whatsapp else null end,
    'pii', v_pii,
    'curriculum', d.curriculum, 'delivery_mode', d.delivery_mode, 'memorized_juz', d.memorized_juz,
    'plan_quarters', d.plan_quarters, 'plan_month', d.plan_month, 'ahkam_courses', coalesce(d.ahkam_courses, '{}'));
end
$$;

create or replace function private.set_student_details(
  p_student uuid, p_full_name text, p_birth_date date, p_gender text, p_national_id text, p_curriculum text,
  p_delivery_mode text, p_memorized_juz int, p_whatsapp text, p_plan_quarters int, p_plan_month date, p_ahkam text[]
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  d public.student_details;
  pr public.profiles;
  v_wa text := nullif(btrim(p_whatsapp), '');
  v_birth date := p_birth_date;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('students.manage', s.home_center_id);
  -- من لا يرى الحقول الشخصية (students.read_pii) لا يمسحها بإرسال قيمة فارغة: تبقى كما هي
  -- D82: رقم الهوية لا يُكتب هنا (المسار المشفّر وحده)؛ p_national_id يُتجاهل
  if not private.has_student_perm('students.read_pii', p_student) then
    select * into d from public.student_details where student_id = p_student;
    select * into pr from public.profiles where id = s.profile_id;
    if p_whatsapp is null then v_wa := d.whatsapp; end if;
    if p_birth_date is null then v_birth := pr.birth_date; end if;
  end if;
  if p_full_name is null or char_length(btrim(p_full_name)) < 2 or p_gender not in ('m', 'f')
     or (p_ahkam is not null and not p_ahkam <@ array['arabic_reading', 'qualifying', 'advanced', 'sanad_qualification', 'sanad', 'qiraat']) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name', 'gender', 'ahkam_courses')));
  end if;
  begin
    update public.profiles set full_name = btrim(p_full_name), birth_date = v_birth, gender = p_gender
    where id = s.profile_id;
    insert into public.student_details (student_id, curriculum, delivery_mode, memorized_juz, whatsapp, plan_quarters, plan_month, ahkam_courses)
    values (p_student, nullif(p_curriculum, ''), nullif(p_delivery_mode, ''), p_memorized_juz, v_wa, p_plan_quarters,
            case when p_plan_month is null then null else date_trunc('month', p_plan_month)::date end, coalesce(p_ahkam, '{}'))
    on conflict (student_id) do update set curriculum = excluded.curriculum, delivery_mode = excluded.delivery_mode,
      memorized_juz = excluded.memorized_juz, whatsapp = excluded.whatsapp, plan_quarters = excluded.plan_quarters, plan_month = excluded.plan_month,
      ahkam_courses = excluded.ahkam_courses;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('curriculum', 'delivery_mode', 'memorized_juz', 'whatsapp', 'plan', 'national_id', 'birth_date')));
  end;
  return private.get_student_details(p_student);
end
$$;

create or replace function private.store_national_id(p_actor uuid, p_person uuid, p_token text, p_last4 text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.national_id_can_write(p_actor, p_person) then perform private.raise_error('forbidden'); end if;
  if (p_token is null) <> (p_last4 is null) or (p_token is not null and (p_token !~ '^v1:' or p_last4 !~ '^[0-9A-Z]{1,4}$')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;
  perform private.act_as(p_actor);
  update public.profiles set national_id_enc = convert_to(p_token, 'UTF8'), national_id_last4 = p_last4 where id = p_person;
  perform audit.log(case when p_token is null then 'national_id_cleared' else 'national_id_set' end, 'profiles', p_person::text, null, array['national_id_enc'], '{}'::jsonb);
end
$$;

drop function public.admin_legacy_national_ids();
drop function public.admin_migrate_national_id(uuid, text, text);
drop function private.migrate_national_id(uuid, text, text);
drop function private.legacy_national_ids();

alter table public.staff_details drop column national_id;
alter table public.student_details drop column national_id;
