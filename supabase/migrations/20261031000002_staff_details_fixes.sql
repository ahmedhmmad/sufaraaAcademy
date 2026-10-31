-- إصلاحات بيانات الطاقم (مراجعة 2026-10-31):
-- 1) رقم الهوية المقنَّع لا يُكتب فوق الرقم الحقيقي: من لا يرى الرقم كاملاً (غير المدير والمشرف العام والسكرتير العام)
--    يحصل عليه مقنَّعاً، فإرساله فارغاً أو مقنَّعاً يُبقي المحفوظ. وأي قيمة فيها '*' لا تكون رقماً حقيقياً فتُهمل لأي فاعل.
--    ويرجع get_staff_details العلم pii ليعرف العميل أن الرقم مقنَّع (كما في بيانات الطالب، D70).
-- 2) قيد الرتبة في تعديل بيانات الطاقم كما في Admin API: لا يعدّل أحد بيانات من رتبته مساوية لرتبته أو أعلى (إلا المدير)،
--    ويعدّل المستخدم بياناته هو بصلاحيته.
-- 3) قراءة البيانات بعضوية **نشطة** فقط (كانت العضوية المنتهية تكفي)، وبصلاحية الأكاديمية لمن لا عضوية له.
-- 4) الجوال المكرر يرجع conflict لا خطأً داخلياً.

create function private.can_see_full_staff_pii() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.actor_ok((select auth.uid())) and exists (
    select 1 from public.user_global_roles r
    where r.user_id = (select auth.uid()) and r.role in ('admin', 'general_supervisor', 'secretary'))
$$;
revoke all on function private.can_see_full_staff_pii() from public, anon, authenticated;

create or replace function private.get_staff_details(p_user uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.staff_details;
  v_full boolean;
begin
  if not (p_user = (select auth.uid())
          or private.has_permission('staff.read', null)
          or exists (select 1 from public.center_memberships m
                     where m.user_id = p_user and m.active and private.has_permission('staff.read', m.center_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.read'));
  end if;
  select * into d from public.staff_details where user_id = p_user;
  if not found then return null; end if;
  v_full := private.can_see_full_staff_pii();
  return jsonb_build_object(
    'national_id', case when d.national_id is null then null when v_full then d.national_id else repeat('*', greatest(char_length(d.national_id) - 4, 0)) || right(d.national_id, 4) end,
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
  v_id text := nullif(btrim(p_national_id), '');
begin
  if not exists (select 1 from public.profiles where id = p_user) then perform private.raise_error('not_found'); end if;
  v_ok := private.has_permission('staff.manage', null)
    or exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active and private.has_permission('staff.manage', m.center_id));
  if not v_ok then perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage')); end if;
  -- الرتبة (كما في admin_op_check): لا تعديل لمن رتبته مساوية أو أعلى، إلا المدير؛ وبيانات المستخدم نفسه مسموحة بصلاحيته
  if p_user <> v_actor and private.user_rank(v_actor) < 5 and private.user_rank(v_actor) <= private.user_rank(p_user) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage', 'reason', 'forbidden:rank'));
  end if;

  -- رقم الهوية: القيمة المقنَّعة ليست رقماً؛ ومن يراه مقنَّعاً لا يمسحه بإرسال فراغ
  if v_id like '%*%' or (v_id is null and not private.can_see_full_staff_pii()) then
    v_id := (select d.national_id from public.staff_details d where d.user_id = p_user);
  end if;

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
    insert into public.staff_details (user_id, national_id, marital_status, residence, qualification, ijaza, memorized, is_muthbit, monthly_reward,
      whatsapp, specialization, work_start, work_end, annual_leave_days, used_leave_days, quran_memorized_parts, quran_mastered_parts,
      full_quran_mastered, quran_level_notes, quran_level_updated_at, tajweed_courses, quran_ijazat, job_roles)
    values (p_user, v_id, nullif(btrim(p_marital_status), ''), nullif(btrim(p_residence), ''),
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
