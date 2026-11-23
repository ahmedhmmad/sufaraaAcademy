-- D155 (spec/64 §8.1): «مدير الأكاديمية» حيث تُذكر الإدارة العليا بالاسم، والكتب الرسمية بالتسلسل الإداري.
-- الجزء الأول: الدوال التي تسمّي أدوار الإدارة، كتعريفاتها الحالية بزيادة academy_director (أو رتبته ووصفه).
CREATE OR REPLACE FUNCTION private.acknowledge_letter(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.letter_recipients; l public.letters; v_me uuid := (select auth.uid()); v_left int;
begin
  select * into l from public.letters where id = p_id;
  if not found or l.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issued')); end if;
  select * into r from public.letter_recipients where letter_id = p_id and user_id = v_me for update;
  if not found then perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_a_recipient')); end if;
  if r.acknowledged_at is not null then return jsonb_build_object('acknowledged_at', r.acknowledged_at); end if;
  update public.letter_recipients set
    acknowledged_at = now(), read_at = coalesce(read_at, now()),
    ack_name = (select coalesce(nullif(honorific, '') || ' ', '') || full_name from public.profiles where id = v_me),
    ack_title = nullif(private.actor_title(v_me), 'المعتمِد'),
    ack_signature_key = private.signature_key_of(v_me)
  where letter_id = p_id and user_id = v_me returning * into r;
  -- اكتمل إقرار الجميع: إشعار الإدارة ومنشئ الكتاب
  select count(*) into v_left from public.letter_recipients where letter_id = p_id and acknowledged_at is null;
  if v_left = 0 then
    perform private.notify(u, 'letter_acks', 'اكتمل الاطلاع: ' || l.title, 'أقرّ كل المستلمين بالاطلاع؛ كشف التوقيعات جاهز',
                           '/correspondence/read/' || l.id, 'letter', l.id)
    from (select l.created_by u union select g.user_id from public.user_global_roles g where g.role in ('admin', 'academy_director', 'general_supervisor', 'secretary')) x
    where u is not null;
  end if;
  return jsonb_build_object('acknowledged_at', r.acknowledged_at);
end
$function$
;

CREATE OR REPLACE FUNCTION private.actor_title(p_user uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(
    (select private.role_title(r.role) from public.user_global_roles r where r.user_id = p_user
      order by case r.role when 'admin' then 1 when 'academy_director' then 2 when 'general_supervisor' then 3 when 'secretary' then 4 else 5 end limit 1),
    private.amir_title(p_user),
    (select private.title_definite(private.role_title('center_supervisor')) from public.center_memberships m where m.user_id = p_user and m.active and m.role = 'center_supervisor' and m.amir_group_id is null limit 1),
    'المعتمِد')
$function$
;

CREATE OR REPLACE FUNCTION private.admin_op_check(p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_kind text;
  v_perm text;
  v_role text;
  v_target uuid;
  v_tkind text;
  v_has_global boolean;
  v_student uuid;
begin
  if p_op = 'users.create' then
    v_kind := p_payload ->> 'kind';
    if v_kind not in ('staff', 'student', 'guardian') then return 'validation:kind'; end if;
    if coalesce(btrim(p_payload ->> 'full_name'), '') = '' then return 'validation:full_name'; end if;
    v_perm := case v_kind
      when 'staff' then 'users.create_staff'
      when 'student' then 'users.create_student'
      else 'users.create_guardian' end;
    if p_payload ? 'global_roles' and jsonb_typeof(p_payload -> 'global_roles') <> 'array' then
      return 'validation:global_roles';
    end if;
    v_has_global := jsonb_array_length(coalesce(p_payload -> 'global_roles', '[]'::jsonb)) > 0;
    v_role := p_payload ->> 'membership_role';

    if v_has_global then
      if v_kind <> 'staff' then return 'validation:global_roles_only_for_staff'; end if;
      if exists (
        select 1 from jsonb_array_elements_text(p_payload -> 'global_roles') g
        where g not in ('admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor',
                        'courses_supervisor', 'accountant')
      ) then return 'validation:global_role'; end if;
      if not private.has_permission_for(p_actor, 'roles.assign_global', null, p_aal) then
        return 'forbidden:roles.assign_global';
      end if;
    end if;

    if v_role is not null then
      if v_kind <> 'staff' or p_center is null then return 'validation:membership'; end if;
      if v_role not in ('center_supervisor', 'teacher', 'staff') then return 'validation:membership_role'; end if;
      if v_role = 'center_supervisor'
         and not private.has_permission_for(p_actor, 'centers.assign_supervisor', p_center, p_aal) then
        return 'forbidden:centers.assign_supervisor';
      end if;
    end if;

    -- D123: موظف بلا مركز ولا منصب مسموح (تُمنح الصلاحيات لاحقاً)، لمن يملك إنشاء الطاقم على مستوى الأكاديمية؛
    -- والفحص الأخير (has_permission_for بلا مركز) يفرض ذلك. والطالب يبقى بمركز.
    if p_center is null and v_kind <> 'staff' and not v_has_global then return 'validation:center_required'; end if;
    if p_center is not null and not exists (select 1 from public.centers c where c.id = p_center and c.active) then
      return 'validation:center';
    end if;

    if v_kind = 'student' and coalesce(p_payload ->> 'username', '') = '' then return 'validation:username'; end if;
    -- D118: لا يُنشأ طالب موجود في المركز (الاسم الكامل نفسه)
    if v_kind = 'student' and p_center is not null
       and private.find_duplicate_student(p_center, p_payload ->> 'full_name', nullif(p_payload ->> 'birth_date', '')::date) is not null then
      return 'validation:duplicate_student';
    end if;
    if v_kind = 'guardian' and coalesce(p_payload ->> 'phone', '') = '' then return 'validation:phone'; end if;
    if v_kind = 'staff' and coalesce(p_payload ->> 'email', p_payload ->> 'username', '') = '' then
      return 'validation:identifier';
    end if;

    -- ربط ولي الأمر بأبنائه عند الإنشاء: صلاحية guardians.link على مركز كل طالب
    if p_payload ? 'guardian_of' then
      if v_kind <> 'guardian' then return 'validation:guardian_of_only_for_guardian'; end if;
      if jsonb_typeof(p_payload -> 'guardian_of') <> 'array'
         or jsonb_array_length(p_payload -> 'guardian_of') > 10 then
        return 'validation:guardian_of';
      end if;
      if exists (
        select 1 from jsonb_array_elements_text(p_payload -> 'guardian_of') x
        where not exists (select 1 from public.students s where s.id::text = x)
      ) then return 'validation:guardian_of_student'; end if;
      if exists (
        select 1 from jsonb_array_elements_text(p_payload -> 'guardian_of') x
        join public.students s on s.id::text = x
        where not private.has_permission_for(p_actor, 'guardians.link', s.home_center_id, p_aal)
      ) then return 'forbidden:guardians.link'; end if;
    end if;

    if not private.has_permission_for(p_actor, v_perm, p_center, p_aal) then
      -- D147: المعلم يضيف طالباً في حلقة يدرّسها، في مركز تلك الحلقة (وفحص التكرار أعلاه كما هو)
      if v_kind = 'student' and not v_has_global and v_role is null and p_center is not null
         and exists (select 1 from public.circles c
                     where c.id = nullif(p_payload ->> 'circle_id', '')::uuid and c.center_id = p_center and c.active
                       and private.has_circle_perm_for(p_actor, 'students.teacher_edit', c.id, p_aal)) then
        return null;
      end if;
      return 'forbidden:' || v_perm;
    end if;
    return null;
  end if;

  -- عمليات على حساب أو جهاز قائم
  if p_op = 'devices.revoke' then
    select d.user_id into v_target from public.devices d
    where d.id = nullif(p_payload ->> 'device_id', '')::uuid;
  else
    v_target := nullif(p_payload ->> 'user_id', '')::uuid;
  end if;
  if v_target is null then return 'not_found'; end if;

  select pr.account_kind into v_tkind from public.profiles pr where pr.id = v_target;
  if v_tkind is null then return 'not_found'; end if;

  if v_target = p_actor and p_op in ('users.disable', 'users.enable', 'users.reset_password', 'users.reset_mfa') then
    return 'forbidden:self';
  end if;

  -- كلمة مرور طالب: مركزه، أو معلم إحدى حلقاته (O)، أو ولي أمره (K). لا قيد رتبة: الطالب بلا دور إداري.
  if p_op = 'users.reset_password' and v_tkind = 'student' then
    select s.id into v_student from public.students s where s.profile_id = v_target;
    if v_student is not null
       and private.has_student_perm_for(p_actor, 'students.reset_password', v_student, p_aal) then
      return null;
    end if;
    if v_student is null
       and private.has_permission_for(p_actor, 'students.reset_password', null, p_aal) then
      return null;  -- حساب طالب بلا صف students بعد: صلاحية الأكاديمية فقط
    end if;
    return 'forbidden:students.reset_password';
  end if;

  if private.user_rank(p_actor) < 5 and private.user_rank(p_actor) <= private.user_rank(v_target) then
    return 'forbidden:rank';
  end if;

  v_perm := case p_op
    when 'users.disable' then 'users.disable'
    when 'users.enable' then 'users.disable'
    when 'users.reset_mfa' then 'users.reset_mfa'
    when 'devices.revoke' then 'devices.revoke'
    when 'users.reset_password' then case v_tkind
      when 'staff' then 'staff.reset_password'
      else 'guardians.reset_password' end
    when 'users.change_username' then case v_tkind
      when 'staff' then 'staff.manage'
      when 'student' then 'students.manage'
      else null end
  end;
  if v_perm is null then return 'validation:no_username_for_kind'; end if;

  -- إعادة تعيين MFA لمدير تتطلب رقابة مزدوجة (SoD-9)، وهي غير مفعّلة بعد
  if p_op = 'users.reset_mfa'
     and exists (select 1 from public.user_global_roles ur where ur.user_id = v_target and ur.role = 'admin') then
    return 'forbidden:dual_control_unavailable';
  end if;

  -- نطاق المركز: حساب الطاقم يُدار بعضوياته الفعلية فقط (لا بمراكز أبنائه إن كان ولي أمر أيضاً)؛
  -- والطالب وولي الأمر بمراكزهم (المركز الأساسي للطالب ومراكز الأبناء)
  if private.has_permission_for(p_actor, v_perm, null, p_aal)
     or exists (
       select 1 from (
         select c from private.staff_center_ids(v_target) c where v_tkind = 'staff'
         union all
         select c from private.user_center_ids(v_target) c where v_tkind <> 'staff'
       ) t
       where private.has_permission_for(p_actor, v_perm, t.c, p_aal)
     ) then
    return null;
  end if;
  return 'forbidden:' || v_perm;
end
$function$
;

CREATE OR REPLACE FUNCTION private.can_manage_documents(p_category text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'academy_director', 'secretary', 'general_supervisor'))
$function$
;

CREATE OR REPLACE FUNCTION private.can_manage_request_types()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'academy_director', 'secretary', 'general_supervisor'))
$function$
;

CREATE OR REPLACE FUNCTION private.can_see_full_staff_pii()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select private.actor_ok((select auth.uid())) and exists (
    select 1 from public.user_global_roles r
    where r.user_id = (select auth.uid()) and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary'))
$function$
;

CREATE OR REPLACE FUNCTION private.is_mgmt()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'academy_director', 'secretary', 'general_supervisor'))
$function$
;

CREATE OR REPLACE FUNCTION private.list_message_recipients(p_q text, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return coalesce((
    select jsonb_agg(x order by x ->> 'name') from (
      select jsonb_build_object('id', p.id, 'name', p.full_name,
        'hint', coalesce(
          (select string_agg(case r.role when 'admin' then 'مدير النظام' when 'academy_director' then 'مدير الأكاديمية' when 'general_supervisor' then 'المشرف العام' when 'secretary' then 'السكرتير العام'
                              when 'hifz_supervisor' then 'مشرف التحفيظ' when 'courses_supervisor' then 'مشرف الدورات' else r.role end, '، ')
             from public.user_global_roles r where r.user_id = p.id),
          (select string_agg(distinct case m.role when 'center_supervisor' then 'مشرف ' when 'teacher' then 'معلم ' else 'موظف ' end || c.name, '، ')
             from public.center_memberships m join public.centers c on c.id = m.center_id where m.user_id = p.id and m.active),
          case p.account_kind when 'student' then 'طالب' when 'guardian' then 'ولي أمر' else '' end)) as x
      from public.profiles p join private.messageable_users(v_actor) u on u.user_id = p.id
      where coalesce(btrim(p_q), '') = '' or p.full_name ilike '%' || btrim(p_q) || '%'
      order by p.full_name limit least(coalesce(p_limit, 20), 50)) t), '[]'::jsonb);
end
$function$
;

CREATE OR REPLACE FUNCTION private.national_id_can_read(p_actor uuid, p_person uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_kind text; v_student uuid;
begin
  if p_actor is null or not private.actor_ok(p_actor) then return false; end if;
  select account_kind into v_kind from public.profiles where id = p_person;
  if v_kind = 'staff' then
    return exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary'));
  elsif v_kind = 'student' then
    select id into v_student from public.students where profile_id = p_person;
    return v_student is not null and private.has_student_perm_for(p_actor, 'students.read_pii', v_student, null);
  end if;
  return false;
end
$function$
;

CREATE OR REPLACE FUNCTION private.set_global_role(p_user uuid, p_role text, p_grant boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := (select auth.uid());
  v_rank int;
  v_role_rank int;
begin
  if not private.has_permission('roles.assign_global', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'roles.assign_global'));
  end if;
  if p_role not in ('admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('role')));
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then perform private.raise_error('not_found'); end if;
  if p_user = v_actor then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'roles.assign_global', 'reason', 'self_role_change'));
  end if;
  if p_grant and not exists (select 1 from public.profiles p where p.id = p_user and p.account_kind = 'staff') then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'not_staff'));
  end if;

  -- الرتبة: المدير 5، المشرف العام 4، السكرتير 3، وغيرها 2
  v_rank := private.user_rank(v_actor);
  v_role_rank := case p_role when 'admin' then 5 when 'academy_director' then 4 when 'general_supervisor' then 4 when 'secretary' then 3 else 2 end;
  if v_rank < 5 and (v_role_rank >= v_rank or private.user_rank(p_user) >= v_rank) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'roles.assign_global', 'reason', 'forbidden:rank'));
  end if;

  if p_grant then
    insert into public.user_global_roles (user_id, role, granted_by) values (p_user, p_role, v_actor)
    on conflict do nothing;
  else
    if p_role = 'admin' and (select count(*) from public.user_global_roles where role = 'admin') <= 1
       and exists (select 1 from public.user_global_roles where user_id = p_user and role = 'admin') then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'last_admin'));
    end if;
    delete from public.user_global_roles where user_id = p_user and role = p_role;
  end if;
  return jsonb_build_object('user_id', p_user,
    'roles', coalesce((select jsonb_agg(role order by role) from public.user_global_roles where user_id = p_user), '[]'::jsonb));
end
$function$
;

CREATE OR REPLACE FUNCTION private.user_rank(p_user uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(max(r), 0) from (
    select case when ur.role in ('admin', 'academy_director', 'general_supervisor', 'secretary') then 5 else 2 end as r
    from public.user_global_roles ur where ur.user_id = p_user
    union all
    select case m.role when 'center_supervisor' then 2 else 1 end
    from public.center_memberships m where m.user_id = p_user and m.active
  ) t
$function$
;

-- ---------------------------------------------------------------- الكتب الرسمية بالتسلسل الإداري
-- من يخاطب من (spec/64 §8.1): مدير النظام والإدارة العليا الجميع؛ وكل مستوى الأعلى منه مباشرة ومن تحته في نطاقه.
create function private.letter_can_address(p_actor uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_actor is distinct from p_target
    and exists (select 1 from public.profiles t where t.id = p_target and t.account_kind = 'staff' and t.active)
    and (
      -- مدير النظام والإدارة العليا: الطاقم كله
      exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary'))
      -- الإدارة الوسطى (رئيسا القسمين وأمير المراكز) إلى العليا
      or ((exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('hifz_supervisor', 'courses_supervisor'))
           or exists (select 1 from public.center_group_amirs a where a.user_id = p_actor and a.active))
          and exists (select 1 from public.user_global_roles r where r.user_id = p_target and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary')))
      -- رئيسا القسمين: مشرفو المراكز
      or (exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('hifz_supervisor', 'courses_supervisor'))
          and exists (select 1 from public.center_memberships m where m.user_id = p_target and m.active and m.role = 'center_supervisor' and m.amir_group_id is null))
      -- ومعلمو قسم كل منهما
      or exists (select 1 from public.user_global_roles r
                   join public.circle_teachers ct on ct.user_id = p_target and ct.valid_to is null
                   join public.circles c on c.id = ct.circle_id and c.active
                  where r.user_id = p_actor
                    and ((r.role = 'hifz_supervisor' and c.type = 'hifz') or (r.role = 'courses_supervisor' and c.type = 'course')))
      -- أمير المراكز: مشرفو مراكز مجموعته ومعلموها
      or exists (select 1 from public.center_group_amirs a
                   join public.center_group_members gm on gm.group_id = a.group_id
                   join public.center_memberships m on m.center_id = gm.center_id and m.active and m.role in ('center_supervisor', 'teacher')
                  where a.user_id = p_actor and a.active and m.user_id = p_target)
      -- مشرف المركز: رئيسا القسمين، وأمير مجموعته، ومعلمو مركزه
      or exists (select 1 from public.center_memberships ma
                  where ma.user_id = p_actor and ma.active and ma.role = 'center_supervisor'
                    and (exists (select 1 from public.user_global_roles r where r.user_id = p_target and r.role in ('hifz_supervisor', 'courses_supervisor'))
                         or exists (select 1 from public.center_group_members gm join public.center_group_amirs a on a.group_id = gm.group_id and a.active
                                     where gm.center_id = ma.center_id and a.user_id = p_target)
                         or exists (select 1 from public.center_memberships mt
                                     where mt.user_id = p_target and mt.center_id = ma.center_id and mt.active and mt.role = 'teacher')))
      -- المعلم: مشرف مركزه (لا أمير المراكز وإن حمل عضوية مشرف آلية، D120)
      or exists (select 1 from public.center_memberships ma
                   join public.center_memberships mt on mt.center_id = ma.center_id and mt.active and mt.role = 'center_supervisor' and mt.amir_group_id is null
                  where ma.user_id = p_actor and ma.active and ma.role = 'teacher' and mt.user_id = p_target)
    )
$$;

-- من تحت الإدارة العليا وأمير المراكز يكتب بالتسلسل: يوقّع بنفسه، ولا محضر، ومستلموه بالتسلسل
create function private.letter_hierarchy_only() returns boolean
language sql stable security definer set search_path = ''
as $$ select not private.can_manage_documents('circular') and cardinality(private.my_amir_centers()) = 0 $$;

revoke all on function private.letter_can_address(uuid, uuid), private.letter_hierarchy_only() from public, anon;
grant execute on function private.letter_can_address(uuid, uuid), private.letter_hierarchy_only() to authenticated;

CREATE OR REPLACE FUNCTION private.can_write_letters()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select private.can_manage_documents('circular') or cardinality(private.my_amir_centers()) > 0
    -- D155: وكل من له مستوى في التسلسل الإداري (رئيسا القسمين ومشرف المركز والمعلم)
    or exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('hifz_supervisor', 'courses_supervisor'))
    or exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role in ('center_supervisor', 'teacher')) $function$
;

CREATE OR REPLACE FUNCTION private.save_letter(p_id uuid, p_kind text, p_title text, p_subject text, p_addressee text, p_greeting text, p_body jsonb, p_closing text, p_issuer_line text, p_signers jsonb, p_meta jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.letters; x jsonb; v_pos int := 0; v_uid uuid; v_name text;
begin
  if p_id is null then
    if not private.can_write_letters() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  else
    select * into l from public.letters where id = p_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
    if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
  end if;
  -- D155: من يكتب بالتسلسل لا يكتب محضراً، ويوقّع كتابه بنفسه فقط
  if private.letter_hierarchy_only() then
    if coalesce(p_kind, 'circular') not in ('circular', 'letter') then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'kind_not_allowed'));
    end if;
    if exists (select 1 from jsonb_array_elements(coalesce(p_signers, '[]'::jsonb)) sg where (sg.value ->> 'user_id') is distinct from (select auth.uid())::text) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'signers_self_only'));
    end if;
  end if;
  if p_body is null or jsonb_typeof(p_body) <> 'array' or jsonb_array_length(p_body) > 300 or not private.letter_body_ok(p_body) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body')));
  end if;
  if p_meta is not null and (jsonb_typeof(p_meta) <> 'object' or char_length(p_meta::text) > 30000) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('meta')));
  end if;
  if p_signers is null or jsonb_typeof(p_signers) <> 'array' or jsonb_array_length(p_signers) > 6 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
  end if;
  begin
    if p_id is null then
      insert into public.letters (kind, title, subject, addressee, greeting, body, closing, issuer_line, center_group_id, created_by, meta)
      values (coalesce(p_kind, 'circular'), btrim(p_title), nullif(btrim(p_subject), ''), nullif(btrim(p_addressee), ''), nullif(btrim(p_greeting), ''),
              p_body, nullif(btrim(p_closing), ''), nullif(btrim(p_issuer_line), ''),
              case when private.can_manage_documents('circular') then null else
                (select a.group_id from public.center_group_amirs a where a.user_id = (select auth.uid()) and a.active order by a.created_at limit 1) end,
              (select auth.uid()), coalesce(p_meta, '{}'::jsonb))
      returning * into l;
    else
      update public.letters set kind = coalesce(p_kind, kind), title = btrim(p_title), subject = nullif(btrim(p_subject), ''),
        addressee = nullif(btrim(p_addressee), ''), greeting = nullif(btrim(p_greeting), ''), body = p_body,
        closing = nullif(btrim(p_closing), ''), issuer_line = nullif(btrim(p_issuer_line), ''), meta = coalesce(p_meta, '{}'::jsonb), updated_at = now()
       where id = p_id returning * into l;
    end if;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'subject', 'addressee', 'body')));
  end;
  -- تعديل النص يُسقط التوقيعات السابقة: الموقّع يعتمد النص الذي رآه
  delete from public.letter_signers where letter_id = l.id;
  for x in select * from jsonb_array_elements(p_signers) loop
    v_pos := v_pos + 1;
    v_uid := (x ->> 'user_id')::uuid;
    select full_name into v_name from public.profiles where id = v_uid and account_kind = 'staff' and active;
    if v_name is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers'))); end if;
    begin
      insert into public.letter_signers (letter_id, user_id, position, name, title, honorific)
        values (l.id, v_uid, v_pos, v_name, btrim(x ->> 'title'),
                case when x ? 'honorific' then nullif(btrim(x ->> 'honorific'), '') else (select honorific from public.profiles where id = v_uid) end);
    exception when check_violation or not_null_violation or unique_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
    end;
    if v_uid <> (select auth.uid()) then
      perform private.notify(v_uid, 'letter_sign', case l.kind when 'minutes' then 'محضر بانتظار توقيعك: ' else 'كتاب بانتظار توقيعك: ' end || l.title, l.subject,
        case l.kind when 'minutes' then '/correspondence/minutes?tab=drafts' else '/correspondence/circulars?tab=drafts' end, 'letter', l.id);
    end if;
  end loop;
  return to_jsonb(l);
end
$function$
;

CREATE OR REPLACE FUNCTION private.send_letter(p_id uuid, p_centers uuid[], p_management boolean, p_users uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.letters; v_amir uuid[] := private.my_amir_centers(); v_n int; v_mgr boolean := private.can_manage_documents('circular');
begin
  select * into l from public.letters where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if l.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issued')); end if;
  -- أمير المراكز يرسل لمراكز مجموعته فقط
  if not v_mgr and cardinality(v_amir) > 0 and exists (select 1 from unnest(coalesce(p_centers, '{}')) c where not (c = any (v_amir))) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'center_not_in_group'));
  end if;
  -- D155: كل مستلم بالتسلسل الإداري
  if exists (
    select 1 from (
      select m.user_id u from public.center_memberships m
       where m.active and m.role = 'center_supervisor' and m.center_id = any (coalesce(p_centers, '{}'))
      union
      select r.user_id from public.user_global_roles r where coalesce(p_management, false) and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary')
      union
      select u from unnest(coalesce(p_users, '{}')) u
    ) x join public.profiles p on p.id = x.u and p.active
    where x.u <> (select auth.uid()) and not private.letter_can_address((select auth.uid()), x.u)) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'recipient_out_of_hierarchy'));
  end if;
  insert into public.letter_recipients (letter_id, user_id, sent_by)
  select distinct p_id, u, (select auth.uid()) from (
    select m.user_id u from public.center_memberships m
     where m.active and m.role = 'center_supervisor' and m.center_id = any (coalesce(p_centers, '{}'))
    union
    select r.user_id from public.user_global_roles r where coalesce(p_management, false) and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary')
    union
    select u from unnest(coalesce(p_users, '{}')) u
  ) x join public.profiles p on p.id = x.u and p.active
  where x.u <> (select auth.uid())
  on conflict (letter_id, user_id) do nothing;
  get diagnostics v_n = row_count;
  perform private.notify(r.user_id, 'letter', case l.kind when 'circular' then 'تعميم جديد: ' when 'minutes' then 'محضر اجتماع: ' else 'كتاب جديد: ' end || l.title,
                         coalesce(l.subject, l.ref_number), '/correspondence/read/' || l.id, 'letter', l.id)
    from public.letter_recipients r where r.letter_id = p_id and r.read_at is null and r.sent_at > now() - interval '5 seconds';
  return jsonb_build_object('id', p_id, 'sent', v_n);
end
$function$
;

CREATE OR REPLACE FUNCTION private.letter_recipient_options()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when private.can_write_letters() then coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'honorific', p.honorific,
      'title', nullif(private.actor_title(p.id), 'المعتمِد'),
      'centers', (select string_agg(distinct c.name, '، ') from public.center_memberships m join public.centers c on c.id = m.center_id where m.user_id = p.id and m.active))
    order by p.full_name), '[]'::jsonb) end
  from public.profiles p where p.account_kind = 'staff' and p.active and private.letter_can_address((select auth.uid()), p.id)
$function$
;

CREATE OR REPLACE FUNCTION private.letter_signer_options()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when private.can_write_letters() then coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.full_name, 'honorific', p.honorific,
      'title', coalesce((select g.title from public.signatories g where g.user_id = p.id and g.active), nullif(private.actor_title(p.id), 'المعتمِد'), ''),
      'has_signature', private.signature_key_of(p.id) is not null)
    order by p.full_name), '[]'::jsonb) end
  from public.profiles p
  where p.account_kind = 'staff' and p.active
    and (not private.letter_hierarchy_only() or p.id = (select auth.uid()))
    and (p.id = (select auth.uid()) or exists (select 1 from public.user_global_roles r where r.user_id = p.id)
         or exists (select 1 from public.signatories g where g.user_id = p.id and g.active)
         or exists (select 1 from public.center_memberships m where m.user_id = p.id and m.active and m.role = 'center_supervisor'))
$function$
;

CREATE OR REPLACE FUNCTION private.letters_counts(p_group text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'inbox_unread', (select count(*) from public.letter_recipients r join public.letters l on l.id = r.letter_id
                      where r.user_id = (select auth.uid()) and r.read_at is null and l.status = 'issued'
                        and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end)),
    'to_sign', (select count(*) from public.letter_signers s join public.letters l on l.id = s.letter_id
                 where s.user_id = (select auth.uid()) and s.signed_at is null and l.status = 'draft'
                   and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end)),
    'can_write', case p_group when 'minutes' then private.can_write_letters() and not private.letter_hierarchy_only() else private.can_write_letters() end,
    'hierarchy_only', private.letter_hierarchy_only(),
    'is_manager', private.can_manage_documents('circular'),
    'amir_centers', to_jsonb(private.my_amir_centers()))
$function$
;
