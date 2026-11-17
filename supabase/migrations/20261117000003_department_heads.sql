-- D110: رئيس قسم الحلقات (hifz_supervisor) ومدير قسم الدورات (courses_supervisor): يشرف كلٌّ على كل حلقات/دورات قسمه
-- في كل المراكز، ويرى طلابها وطاقمها (بقيد النوع)، ويضيف الطلاب والمعلمين ويعدّلهم في قسمه (خطة spec/36).
-- الصلاحيات في 20261117000002 (مؤهِّل h/c على القراءة والإدارة)؛ هنا الدوال التي تقرؤها.

-- هل الفاعل رئيس قسم (أحد الدورين)؟ شرط رخيص يسبق أي فحص أثقل فلا يتأثر غيرهما بالأداء
create function private.has_dept_role(p_actor uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('hifz_supervisor', 'courses_supervisor')) $$;

-- هل يملك الفاعل الصلاحية بأي من نوعي القسم (دون تحديد حلقة)؟
create function private.dept_has(p_actor uuid, p_perm text, p_aal text default null) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.has_permission_for(p_actor, p_perm, null, p_aal, 'hifz') or private.has_permission_for(p_actor, p_perm, null, p_aal, 'course')
$$;

-- ---------------------------------------------------------------- الصلاحية على طالب: فرع القسم
-- كل ما في الدالة السابقة، مع فرعين لرئيس القسم: (1) للطالب تسجيل (أي حالة) في حلقة من نوع القسم،
-- (2) أنشأه هو بنفسه (لم يُسجَّل بعد في حلقة، فيبقى مرئياً له حتى يُسجَّل)
create or replace function private.has_student_perm_for(p_actor uuid, p_perm text, p_student uuid, p_aal text default null)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.students s
    where s.id = p_student and (
      private.has_permission_for(p_actor, p_perm, s.home_center_id, p_aal)
      or (private.actor_ok(p_actor) and not private.perm_is_sensitive(p_perm) and (
        (private.role_scope_allows('teacher', p_perm, 'circle') and exists (
              select 1 from public.enrollments e
              where e.student_id = s.id and e.status = 'active' and private.teaches_circle_for(p_actor, e.circle_id)))
        or (private.role_scope_allows('student', p_perm, 'self') and s.profile_id = p_actor)
        or (private.role_scope_allows('guardian', p_perm, 'children') and exists (
              select 1 from public.guardian_students g where g.student_id = s.id and g.guardian_id = p_actor))
      ))
      or (private.has_dept_role(p_actor) and (
        exists (select 1 from public.enrollments e join public.circles c on c.id = e.circle_id
                where e.student_id = s.id and private.has_permission_for(p_actor, p_perm, c.center_id, p_aal, c.type))
        or (s.created_by = p_actor and private.dept_has(p_actor, p_perm, p_aal))))
    )
  )
$$;

create function private.require_student_perm(p_perm text, p_student uuid) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_student_perm(p_perm, p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', p_perm));
  end if;
end
$$;

-- ---------------------------------------------------------------- الصلاحية على موظف: فرع القسم
-- معلمو حلقات القسم (بالنوع) ومن أنشأه رئيس القسم بنفسه قبل إسناده
create function private.dept_staff_access(p_user uuid, p_perm text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and private.has_dept_role((select auth.uid())) and (
    exists (select 1 from public.circle_teachers ct join public.circles c on c.id = ct.circle_id
            where ct.user_id = p_user and ct.valid_to is null
              and private.has_permission_for((select auth.uid()), p_perm, c.center_id, (select auth.jwt() ->> 'aal'), c.type))
    or exists (select 1 from public.profiles x where x.id = p_user and x.created_by = (select auth.uid())
               and private.dept_has((select auth.uid()), p_perm, (select auth.jwt() ->> 'aal'))))
$$;

create or replace function private.can_see_profile(p uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select (p = (select auth.uid()) and private.current_user_enabled())
  or (private.current_user_active() and (
    private.has_permission('staff.read', null)
    or private.shares_center_with(p, 'staff.read')
    or exists (select 1 from public.students s where s.profile_id = p and private.has_student_perm('students.read', s.id))
    or exists (select 1 from public.guardian_students g where g.guardian_id = p and private.has_student_perm('students.read', g.student_id))
    or exists (select 1 from public.circle_teachers ct
               where ct.user_id = p and ct.valid_to is null and private.has_circle_perm('circles.read', ct.circle_id))
    or private.dept_staff_access(p, 'staff.read')
  ))
$$;

drop policy center_memberships_select on public.center_memberships;
create policy center_memberships_select on public.center_memberships for select to authenticated
  using ((user_id = (select auth.uid()) and private.current_user_enabled())
         or (private.current_user_active() and (private.has_permission('staff.read', center_id) or private.dept_staff_access(user_id, 'staff.read'))));

-- ---------------------------------------------------------------- تعديل طالب وموظف: صلاحية القسم

create or replace function private.update_student(p_student uuid, p_home_center uuid, p_joined_at date, p_status text, p_initial_level text, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.students;
  v_status text;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_student_perm('students.manage', s.id);
  perform private.check_version(p_expected_version, s.version);
  v_status := coalesce(p_status, s.status);
  if v_status not in ('active', 'suspended', 'left', 'graduated', 'expelled') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('status')));
  end if;

  -- نقل إلى مركز آخر: صلاحية على المركزين، وتُنهى تسجيلاته النشطة (حلقات المركز القديم)
  if p_home_center is not null and p_home_center <> s.home_center_id then
    perform private.require_perm('students.manage', p_home_center);
    if not exists (select 1 from public.centers where id = p_home_center and active) then perform private.raise_error('not_found'); end if;
    update public.enrollments set status = 'transferred', end_date = current_date
    where student_id = s.id and status = 'active';
  end if;
  -- مغادرة أو تخرج أو إيقاف: تنتهي التسجيلات النشطة
  if v_status in ('left', 'graduated', 'suspended', 'expelled') and s.status = 'active' then
    update public.enrollments set status = 'ended', end_date = current_date
    where student_id = s.id and status = 'active';
  end if;

  update public.students set
    home_center_id = coalesce(p_home_center, home_center_id),
    joined_at = coalesce(p_joined_at, joined_at),
    status = v_status,
    left_at = case when v_status in ('left', 'expelled') then coalesce(left_at, current_date) else null end,
    initial_level = case when p_initial_level is null then initial_level else nullif(btrim(p_initial_level), '') end
  where id = s.id returning * into s;
  return to_jsonb(s);
end
$function$;

CREATE OR REPLACE FUNCTION private.set_student_details(p_student uuid, p_full_name text, p_birth_date date, p_gender text, p_national_id text, p_curriculum text, p_delivery_mode text, p_memorized_juz integer, p_whatsapp text, p_plan_quarters numeric, p_plan_month date, p_ahkam text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.students;
  d public.student_details;
  pr public.profiles;
  v_wa text := nullif(btrim(p_whatsapp), '');
  v_birth date := p_birth_date;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_student_perm('students.manage', s.id);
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
$function$;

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
          or private.dept_staff_access(p_user, 'staff.read')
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
  v_ok := private.has_permission('staff.manage', null) or private.dept_staff_access(p_user, 'staff.manage')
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

-- ---------------------------------------------------------------- الامتيازات (لا تنفيذ لـ anon)
revoke all on function private.has_dept_role(uuid), private.dept_has(uuid, text, text), private.require_student_perm(text, uuid),
  private.dept_staff_access(uuid, text) from public, anon;
grant execute on function private.has_dept_role(uuid), private.dept_has(uuid, text, text), private.require_student_perm(text, uuid),
  private.dept_staff_access(uuid, text) to authenticated;
