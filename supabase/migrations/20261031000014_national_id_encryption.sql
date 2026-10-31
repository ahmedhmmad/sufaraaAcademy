-- D82 الجزء ب: تشفير رقم الهوية (D29). التشفير وفكه في خادم Next.js وحده (lib/server/pii.ts)، والمفتاح خارج Postgres.
-- القاعدة تحفظ النص المشفر في profiles.national_id_enc وآخر أربع خانات في profiles.national_id_last4 (للعرض المقنَّع)،
-- وتقرر الصلاحية فقط. هذا النشر الأول **إضافي**: الأعمدة النصية القديمة (staff_details.national_id و student_details.national_id)
-- تبقى مقروءة حتى يحوّلها scripts/encrypt-national-ids.mjs، ثم يحذفها نشر ثانٍ مستقل (لا فقد بيانات).
-- set_staff_details و set_student_details **لم تعودا تكتبان رقم الهوية** (كانتا تمسحانه بقيمة فارغة).

-- ---------------------------------------------------------------- الصلاحية (بفاعل صريح: تُستدعى بصفة المستخدم، ويعيدها service_role)
-- الكتابة: الطاقم بقواعد set_staff_details (staff.manage عامة أو على مركز عضوية نشطة، وقيد الرتبة إلا لنفسه)؛
-- الطالب بـ students.manage على مركزه. ولي الأمر: لا رقم هوية له في النظام.
create function private.national_id_can_write(p_actor uuid, p_person uuid) returns boolean
language plpgsql stable security definer set search_path = ''
as $$
declare v_kind text; v_student public.students;
begin
  if p_actor is null or not private.actor_ok(p_actor) then return false; end if;
  select account_kind into v_kind from public.profiles where id = p_person;
  if v_kind = 'staff' then
    if not (private.has_permission_for(p_actor, 'staff.manage', null)
            or exists (select 1 from public.center_memberships m where m.user_id = p_person and m.active
                       and private.has_permission_for(p_actor, 'staff.manage', m.center_id))) then
      return false;
    end if;
    return p_person = p_actor or private.user_rank(p_actor) >= 5 or private.user_rank(p_actor) > private.user_rank(p_person);
  elsif v_kind = 'student' then
    select * into v_student from public.students where profile_id = p_person;
    return found and private.has_permission_for(p_actor, 'students.manage', v_student.home_center_id);
  end if;
  return false;
end
$$;

-- قراءة الرقم كاملاً: الطاقم للمدير والمشرف العام والسكرتير العام (كما في get_staff_details)؛ الطالب بـ students.read_pii
create function private.national_id_can_read(p_actor uuid, p_person uuid) returns boolean
language plpgsql stable security definer set search_path = ''
as $$
declare v_kind text; v_student uuid;
begin
  if p_actor is null or not private.actor_ok(p_actor) then return false; end if;
  select account_kind into v_kind from public.profiles where id = p_person;
  if v_kind = 'staff' then
    return exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('admin', 'general_supervisor', 'secretary'));
  elsif v_kind = 'student' then
    select id into v_student from public.students where profile_id = p_person;
    return v_student is not null and private.has_student_perm_for(p_actor, 'students.read_pii', v_student, null);
  end if;
  return false;
end
$$;

-- بصفة المستخدم (يستدعيها خادم Next.js بتوكنه قبل التشفير أو الفك)
create function private.authorize_national_id(p_person uuid, p_mode text) returns boolean
language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_mode not in ('read', 'write') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('mode')));
  end if;
  if not exists (select 1 from public.profiles where id = p_person) then perform private.raise_error('not_found'); end if;
  if (p_mode = 'write' and not private.national_id_can_write((select auth.uid()), p_person))
     or (p_mode = 'read' and not private.national_id_can_read((select auth.uid()), p_person)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', case p_mode when 'write' then 'national_id.write' else 'national_id.read' end));
  end if;
  return true;
end
$$;

create function public.authorize_national_id(p_person uuid, p_mode text) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.authorize_national_id(p_person, p_mode) $$;

-- ---------------------------------------------------------------- الحفظ والقراءة (service_role فقط؛ تعيد فحص الصلاحية بالفاعل)
create function private.store_national_id(p_actor uuid, p_person uuid, p_token text, p_last4 text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.national_id_can_write(p_actor, p_person) then perform private.raise_error('forbidden'); end if;
  if (p_token is null) <> (p_last4 is null) or (p_token is not null and (p_token !~ '^v1:' or p_last4 !~ '^[0-9A-Z]{1,4}$')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;
  perform private.act_as(p_actor);
  update public.profiles set national_id_enc = convert_to(p_token, 'UTF8'), national_id_last4 = p_last4 where id = p_person;
  -- القيمة القديمة غير المشفرة تُمسح بمجرد وجود البديل (أو الحذف)
  update public.staff_details set national_id = null where user_id = p_person and national_id is not null;
  update public.student_details d set national_id = null from public.students s
   where s.id = d.student_id and s.profile_id = p_person and d.national_id is not null;
  perform audit.log(case when p_token is null then 'national_id_cleared' else 'national_id_set' end, 'profiles', p_person::text, null, array['national_id_enc'], '{}'::jsonb);
end
$$;

create function private.fetch_national_id(p_actor uuid, p_person uuid) returns text
language plpgsql security definer set search_path = ''
as $$
declare v bytea;
begin
  if not private.national_id_can_read(p_actor, p_person) then perform private.raise_error('forbidden'); end if;
  select national_id_enc into v from public.profiles where id = p_person;
  if v is null then return null; end if;
  perform private.act_as(p_actor);
  perform audit.log('national_id_read', 'profiles', p_person::text, null, null, '{}'::jsonb);
  return convert_from(v, 'UTF8');
end
$$;

-- التحويل لمرة واحدة (scripts/encrypt-national-ids.mjs): القيم النصية القائمة ← مشفرة. لا يُستعمل إلا والقيمة القديمة موجودة
create function private.legacy_national_ids() returns table (person uuid, kind text, national_id text)
language sql stable security definer set search_path = ''
as $$
  select sd.user_id, 'staff', sd.national_id from public.staff_details sd where sd.national_id is not null
  union all
  select s.profile_id, 'student', d.national_id from public.student_details d join public.students s on s.id = d.student_id where d.national_id is not null
$$;

create function private.migrate_national_id(p_person uuid, p_token text, p_last4 text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if p_token !~ '^v1:' or p_last4 !~ '^[0-9A-Z]{1,4}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;
  if not exists (select 1 from private.legacy_national_ids() l where l.person = p_person) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_legacy_national_id'));
  end if;
  update public.profiles set national_id_enc = convert_to(p_token, 'UTF8'), national_id_last4 = p_last4 where id = p_person;
  update public.staff_details set national_id = null where user_id = p_person;
  update public.student_details d set national_id = null from public.students s where s.id = d.student_id and s.profile_id = p_person;
  perform audit.log('national_id_migrated', 'profiles', p_person::text, null, array['national_id_enc'], '{}'::jsonb);
end
$$;

create function public.admin_store_national_id(p_actor uuid, p_person uuid, p_token text, p_last4 text) returns void
language sql security invoker set search_path = '' as $$ select private.store_national_id(p_actor, p_person, p_token, p_last4) $$;
create function public.admin_fetch_national_id(p_actor uuid, p_person uuid) returns text
language sql security invoker set search_path = '' as $$ select private.fetch_national_id(p_actor, p_person) $$;
create function public.admin_legacy_national_ids() returns table (person uuid, kind text, national_id text)
language sql stable security invoker set search_path = '' as $$ select * from private.legacy_national_ids() $$;
create function public.admin_migrate_national_id(p_person uuid, p_token text, p_last4 text) returns void
language sql security invoker set search_path = '' as $$ select private.migrate_national_id(p_person, p_token, p_last4) $$;

revoke all on function private.national_id_can_write(uuid, uuid), private.national_id_can_read(uuid, uuid),
  private.store_national_id(uuid, uuid, text, text), private.fetch_national_id(uuid, uuid),
  private.legacy_national_ids(), private.migrate_national_id(uuid, text, text) from public, anon, authenticated;
grant execute on function private.store_national_id(uuid, uuid, text, text), private.fetch_national_id(uuid, uuid),
  private.legacy_national_ids(), private.migrate_national_id(uuid, text, text) to service_role;
revoke all on function public.admin_store_national_id(uuid, uuid, text, text), public.admin_fetch_national_id(uuid, uuid),
  public.admin_legacy_national_ids(), public.admin_migrate_national_id(uuid, text, text) from public, anon, authenticated;
grant execute on function public.admin_store_national_id(uuid, uuid, text, text), public.admin_fetch_national_id(uuid, uuid),
  public.admin_legacy_national_ids(), public.admin_migrate_national_id(uuid, text, text) to service_role;
-- الفاعل من الجلسة نفسها (auth.uid)؛ دالتا الصلاحية بفاعل صريح لا تُمنحان للمستخدم (لا يستعلم عن صلاحيات غيره)
revoke all on function private.authorize_national_id(uuid, text), public.authorize_national_id(uuid, text) from public, anon;
grant execute on function private.authorize_national_id(uuid, text), public.authorize_national_id(uuid, text) to authenticated;

-- ---------------------------------------------------------------- العرض والكتابة القائمة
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
    'national_id', case
      when v_enc then '******' || coalesce(v_last4, '')
      when d.national_id is null then null
      when v_full then d.national_id
      else repeat('*', greatest(char_length(d.national_id) - 4, 0)) || right(d.national_id, 4) end,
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

  -- D82: رقم الهوية لا يُكتب هنا (يُكتب مشفراً عبر PUT /api/v1/people/{id}/national-id)؛ p_national_id يُتجاهل
  -- والقيمة القديمة (غير المشفرة، حتى يحوّلها السكربت) تبقى كما هي
  v_id := (select d.national_id from public.staff_details d where d.user_id = p_user);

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
    'national_id', case
      when pr.national_id_enc is not null then '******' || coalesce(pr.national_id_last4, '')
      when d.national_id is null then null
      when v_pii then d.national_id
      else repeat('*', greatest(char_length(d.national_id) - 4, 0)) || right(d.national_id, 4) end,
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
  v_id text;
  v_wa text := nullif(btrim(p_whatsapp), '');
  v_birth date := p_birth_date;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('students.manage', s.home_center_id);
  -- من لا يرى الحقول الشخصية (students.read_pii) لا يمسحها بإرسال قيمة فارغة: تبقى كما هي
  -- D82: رقم الهوية لا يُكتب هنا (المسار المشفّر وحده)؛ p_national_id يُتجاهل والقيمة القائمة تبقى
  v_id := (select x.national_id from public.student_details x where x.student_id = p_student);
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
    insert into public.student_details (student_id, national_id, curriculum, delivery_mode, memorized_juz, whatsapp, plan_quarters, plan_month, ahkam_courses)
    values (p_student, v_id, nullif(p_curriculum, ''), nullif(p_delivery_mode, ''), p_memorized_juz, v_wa, p_plan_quarters,
            case when p_plan_month is null then null else date_trunc('month', p_plan_month)::date end, coalesce(p_ahkam, '{}'))
    on conflict (student_id) do update set national_id = excluded.national_id, curriculum = excluded.curriculum, delivery_mode = excluded.delivery_mode,
      memorized_juz = excluded.memorized_juz, whatsapp = excluded.whatsapp, plan_quarters = excluded.plan_quarters, plan_month = excluded.plan_month,
      ahkam_courses = excluded.ahkam_courses;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('curriculum', 'delivery_mode', 'memorized_juz', 'whatsapp', 'plan', 'national_id', 'birth_date')));
  end;
  return private.get_student_details(p_student);
end
$$;
