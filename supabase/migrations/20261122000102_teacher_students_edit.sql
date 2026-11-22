-- D147 (spec/60، بطلب المالك 2026-11-22): المعلم يضيف طلاب حلقاته ويعدّلهم، وخطة شهرية مستقلة لكل شهر تسري حتى تُعدَّل،
-- ورقم ولي الأمر، وتنبيه «زيادة الخطة» و«تخفيف الخطة»، وترتيب الطالب في حلقته.

-- ── رقم ولي الأمر (E.164) ──
alter table public.student_details add column guardian_phone text check (guardian_phone ~ '^\+[1-9][0-9]{6,14}$');

-- ── الخطة الشهرية: صف لكل شهر، ولا يُمحى ما قبله ──
create table public.student_month_plans (
  student_id uuid not null references public.students (id),
  month date not null check (month = date_trunc('month', month)::date),
  quarters int not null check (quarters between 0 and 2400),
  set_by uuid,
  set_at timestamptz not null default now(),
  primary key (student_id, month)
);
create trigger trg_audit after insert or update or delete on public.student_month_plans for each row execute function private.audit_row();
alter table public.student_month_plans enable row level security;
alter table public.student_month_plans force row level security;
revoke all on public.student_month_plans from anon, authenticated;
grant select on public.student_month_plans to authenticated;
create policy student_month_plans_select on public.student_month_plans for select to authenticated
  using (private.has_student_perm('students.read', student_id));

-- الخطط الحالية تُنقل كما هي (والخطة بلا شهر تُنسب إلى شهر آخر تعديل لها)
insert into public.student_month_plans (student_id, month, quarters, set_by, set_at)
select d.student_id, date_trunc('month', coalesce(d.plan_month, d.updated_at::date))::date, d.plan_quarters,
       coalesce(d.updated_by, d.created_by), d.updated_at
from public.student_details d
where d.plan_quarters is not null and d.plan_quarters between 0 and 2400;

-- الخطة السارية لشهر: آخر خطة شهرها لا يتجاوزه
create function private.student_plan_for(p_student uuid, p_month date) returns int
language sql stable security definer set search_path = ''
as $$
  select p.quarters from public.student_month_plans p
  where p.student_id = p_student and p.month <= date_trunc('month', p_month)::date
  order by p.month desc limit 1
$$;

create function private.put_month_plan(p_student uuid, p_month date, p_quarters int) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.student_month_plans (student_id, month, quarters, set_by, set_at)
  values (p_student, date_trunc('month', p_month)::date, p_quarters, (select auth.uid()), now())
  on conflict (student_id, month) do update set quarters = excluded.quarters, set_by = excluded.set_by, set_at = excluded.set_at;
end
$$;

-- ── التنبيه: مقارنة بخطة الطالب نفسه ──
-- بلوغ الخطة يظهر فوراً؛ والوتيرة المتوقعة (المنجز ÷ الأيام المنقضية × أيام الشهر) بعد مضي ثلث الشهر فقط
create function private.plan_alert(p_plan numeric, p_done numeric, p_elapsed int, p_days int) returns text
language plpgsql immutable set search_path = ''
as $$
declare
  v numeric;
begin
  if p_plan is null or p_plan <= 0 then return null; end if;
  if coalesce(p_done, 0) >= p_plan then return 'increase'; end if;
  if p_elapsed is null or p_days is null or p_elapsed < 1 or p_elapsed * 3 < p_days then return null; end if;
  v := coalesce(p_done, 0) * p_days / p_elapsed;
  return case when v > p_plan then 'increase' when v < p_plan then 'decrease' end;
end
$$;

-- تنبيهات المعلم لطلاب حلقاته الحالية (التحفيظ) في الشهر الجاري
create function private.teacher_plan_alerts(p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return coalesce((
    select jsonb_agg(x order by x ->> 'name') from (
      select distinct on (s.id) jsonb_build_object(
          'student_id', s.id, 'name', p.full_name, 'circle_id', c.id,
          'plan', pl.q, 'done', dn.q,
          'alert', private.plan_alert(pl.q, dn.q, (t.today - t.m0) + 1, (t.m1 - t.m0))) as x
        from public.circle_teachers ct
        join public.circles c on c.id = ct.circle_id and c.active and c.type = 'hifz'
        join public.enrollments e on e.circle_id = c.id and e.status = 'active'
        join public.students s on s.id = e.student_id and s.status = 'active'
        join public.profiles p on p.id = s.profile_id
        cross join lateral (select private.center_today(c.center_id) as today) d0
        cross join lateral (select d0.today, date_trunc('month', d0.today)::date as m0,
                                   (date_trunc('month', d0.today) + interval '1 month')::date as m1) t
        cross join lateral (select private.student_plan_for(s.id, t.m0) as q) pl
        cross join lateral (select coalesce(sum(w.quarters), 0) as q from public.student_work w
                             where w.student_id = s.id and w.kind = 'new_memorization' and w.voided_at is null
                               and w.work_date >= t.m0 and w.work_date < t.m1) dn
       where ct.user_id = v_me and ct.valid_to is null and (p_circle is null or c.id = p_circle)
       order by s.id, c.name
    ) z), '[]'::jsonb);
end
$$;

-- ── ترتيب الطالب في حلقته هذا الشهر بنقاط «الأكثر اجتهاداً» وأوزانها ──
create function private.student_month_score(p_student uuid, p_from date, p_to date, p_w jsonb) returns numeric
language sql stable security definer set search_path = ''
as $$
  select round(
      coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0) / 4.0 * coalesce((p_w ->> 'new_pages')::numeric, 0)
    + coalesce(sum(w.quarters) filter (where w.kind = 'review'), 0) / 4.0 * coalesce((p_w ->> 'review_pages')::numeric, 0)
    + coalesce(sum(w.quarters) filter (where w.kind = 'reading'), 0) / 4.0 * coalesce((p_w ->> 'reading_pages')::numeric, 0)
    + coalesce(sum(w.quarters) filter (where w.kind = 'tathbeet'), 0) / 4.0 * coalesce((p_w ->> 'tathbeet_pages')::numeric, 0)
    + count(distinct w.work_date) * coalesce((p_w ->> 'work_days')::numeric, 0)
    + (select count(*) from public.student_attendance sa where sa.student_id = p_student and sa.status in ('present', 'late')
         and sa.work_date between p_from and p_to) * coalesce((p_w ->> 'attendance_days')::numeric, 0), 2)
  from public.student_work w
  where w.student_id = p_student and w.voided_at is null and w.kind <> 'new_assignment' and w.work_date between p_from and p_to
$$;

create function private.student_circle_rank(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_w jsonb;
begin
  if not private.has_student_perm('students.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.read'));
  end if;
  select weights into v_w from public.ranking_config where id = 1;
  return coalesce((
    select jsonb_agg(jsonb_build_object('circle_id', r.circle_id, 'circle', r.circle, 'rank', r.rk, 'total', r.total, 'score', r.score) order by r.circle)
    from (
      select x.circle_id, x.circle, x.student_id, x.score,
             rank() over (partition by x.circle_id order by x.score desc) as rk,
             count(*) over (partition by x.circle_id) as total
      from (
        select c.id as circle_id, c.name as circle, e2.student_id,
               private.student_month_score(e2.student_id, date_trunc('month', private.center_today(c.center_id))::date,
                                           private.center_today(c.center_id), v_w) as score
        from public.enrollments e
        join public.circles c on c.id = e.circle_id
        join public.enrollments e2 on e2.circle_id = c.id and e2.status = 'active'
        join public.students s2 on s2.id = e2.student_id and s2.status = 'active'
        where e.student_id = p_student and e.status = 'active'
      ) x
    ) r where r.student_id = p_student), '[]'::jsonb);
end
$$;

-- ── حفظ المعلم لطالب من طلاب حلقاته: الاسم والجنس والبرنامج الفرعي والرقمان وخطة الشهر ──
-- الرقمان: الفارغ يُبقي القائم (المعلم لا يقرأهما كاملين، D82). والبرنامج الفرعي على تسجيل الطالب في حلقة يدرّسها.
create function private.teacher_save_student(
  p_student uuid, p_full_name text, p_gender text, p_program text, p_course_program uuid,
  p_whatsapp text, p_guardian_phone text, p_plan_quarters int
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  e public.enrollments;
  c public.circles;
  v_wa text := nullif(btrim(p_whatsapp), '');
  v_gp text := nullif(btrim(p_guardian_phone), '');
  v_month date;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('students.teacher_edit', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.teacher_edit'));
  end if;
  if p_full_name is null or char_length(btrim(p_full_name)) < 2 or p_gender not in ('m', 'f')
     or (p_plan_quarters is not null and p_plan_quarters not between 0 and 2400) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name', 'gender', 'plan')));
  end if;

  update public.profiles set full_name = btrim(p_full_name), gender = p_gender where id = s.profile_id;
  begin
    insert into public.student_details as d (student_id, whatsapp, guardian_phone)
    values (p_student, v_wa, v_gp)
    on conflict (student_id) do update set whatsapp = coalesce(v_wa, d.whatsapp), guardian_phone = coalesce(v_gp, d.guardian_phone);
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('whatsapp', 'guardian_phone')));
  end;

  -- البرنامج الفرعي: تسجيل الطالب في حلقة يدرّسها هذا المعلم
  select en.* into e from public.enrollments en
  where en.student_id = p_student and en.status = 'active' and private.teaches_circle_for((select auth.uid()), en.circle_id)
  order by en.start_date desc limit 1 for update;
  if found then
    select * into c from public.circles where id = e.circle_id;
    if c.type = 'hifz' and p_program is not null and p_program is distinct from e.program then
      if not exists (select 1 from public.hifz_programs h where h.code = p_program and h.active and h.course_program_id is null) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
      end if;
      -- حلقة التحفيظ قد تضم برنامجاً لم تكن تقدّمه (مثل «قراءة عربية»): يُضاف إلى برامجها (إجابة المالك، spec/60)
      if not (p_program = any (c.programs)) then
        update public.circles set programs = array_append(programs, p_program) where id = c.id;
      end if;
      update public.enrollments set program = p_program where id = e.id;
    elsif c.type = 'course' and p_course_program is not null and p_course_program is distinct from e.course_program_id then
      if not exists (select 1 from public.programs pr where pr.id = p_course_program and pr.type = 'course' and pr.active) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
      end if;
      update public.enrollments set course_program_id = p_course_program, program = null where id = e.id;
    end if;
  end if;

  -- خطة الشهر الجاري: صف مستقل لهذا الشهر، والحقلان القديمان يبقيان متزامنين لشاشات الإشراف
  if p_plan_quarters is not null then
    v_month := date_trunc('month', private.center_today(s.home_center_id))::date;
    perform private.put_month_plan(p_student, v_month, p_plan_quarters);
    update public.student_details set plan_quarters = p_plan_quarters, plan_month = v_month where student_id = p_student;
  end if;
  return private.get_student_details(p_student);
end
$$;

revoke all on function private.student_plan_for(uuid, date), private.put_month_plan(uuid, date, int), private.plan_alert(numeric, numeric, int, int),
  private.teacher_plan_alerts(uuid), private.student_month_score(uuid, date, date, jsonb), private.student_circle_rank(uuid),
  private.teacher_save_student(uuid, text, text, text, uuid, text, text, int) from public, anon;
grant execute on function private.student_plan_for(uuid, date), private.plan_alert(numeric, numeric, int, int),
  private.teacher_plan_alerts(uuid), private.student_circle_rank(uuid),
  private.teacher_save_student(uuid, text, text, text, uuid, text, text, int) to authenticated;

create function public.teacher_plan_alerts(p_circle uuid default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_plan_alerts(p_circle) $$;
create function public.student_circle_rank(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.student_circle_rank(p_student) $$;
create function public.teacher_save_student(
  p_student uuid, p_full_name text, p_gender text, p_program text default null, p_course_program uuid default null,
  p_whatsapp text default null, p_guardian_phone text default null, p_plan_quarters int default null
) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.teacher_save_student(p_student, p_full_name, p_gender, p_program, p_course_program, p_whatsapp, p_guardian_phone, p_plan_quarters) $$;
revoke all on function public.teacher_plan_alerts(uuid), public.student_circle_rank(uuid),
  public.teacher_save_student(uuid, text, text, text, uuid, text, text, int) from public, anon;
grant execute on function public.teacher_plan_alerts(uuid), public.student_circle_rank(uuid),
  public.teacher_save_student(uuid, text, text, text, uuid, text, text, int) to authenticated;

-- ════ الدوال المعدَّلة ════
-- users.create: المعلم يضيف طالباً في حلقة يدرّسها (D147)
create or replace function private.admin_op_check(
  p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb
) returns text
language plpgsql stable security definer
set search_path = ''
as $$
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
        where g not in ('admin', 'general_supervisor', 'secretary', 'hifz_supervisor',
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
$$;

-- enroll_student: المعلم يسجّل في حلقته طالباً جديداً لا تسجيل له (D147)
create or replace function private.enroll_student(p_student uuid, p_circle uuid, p_start_date date, p_client_op_id uuid, p_program text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  e public.enrollments;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  -- D147: معلم الحلقة يسجّل فيها طالباً جديداً من مركزها لا تسجيل له في أي حلقة (لا ينقل طالباً قائماً)
  if not (private.has_circle_perm('students.teacher_edit', p_circle)
          and exists (select 1 from public.students s where s.id = p_student and s.home_center_id = c.center_id and s.status = 'active')
          and not exists (select 1 from public.enrollments x where x.student_id = p_student)) then
    perform private.require_perm('enrollments.manage', c.center_id, c.type);
  end if;
  if p_client_op_id is not null then
    select * into e from public.enrollments where created_by = (select auth.uid()) and client_op_id = p_client_op_id;
    if found then return to_jsonb(e); end if;
  end if;
  begin
    insert into public.enrollments (student_id, circle_id, center_id, start_date, client_op_id, program)
    values (p_student, p_circle, c.center_id, coalesce(p_start_date, current_date), p_client_op_id, p_program)
    returning * into e;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date', 'program')));
  end;
  return to_jsonb(e);
end
$$;

-- set_student_details: خطة الشهر تُكتب في الجدول الشهري أيضاً (D147)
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
  if p_plan_month is not null and p_plan_quarters is not null then
    perform private.put_month_plan(p_student, p_plan_month, round(p_plan_quarters)::int);
  end if;
  return private.get_student_details(p_student);
end
$function$;

-- get_student_details: رقم ولي الأمر، والرقمان مقنَّعان لمن لا يقرأ البيانات الشخصية، وخطة الشهر السارية (D147)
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
    'guardian_phone', case when v_pii then d.guardian_phone else null end,
    'whatsapp_last4', right(d.whatsapp, 4), 'guardian_phone_last4', right(d.guardian_phone, 4),
    'pii', v_pii,
    'curriculum', d.curriculum, 'delivery_mode', d.delivery_mode, 'memorized_juz', d.memorized_juz,
    'plan_quarters', d.plan_quarters, 'plan_month', d.plan_month, 'ahkam_courses', coalesce(d.ahkam_courses, '{}'),
    'month_plan', private.student_plan_for(p_student, private.center_today(s.home_center_id)));
end
$$;

-- teacher_plan_progress: الخطة السارية من الجدول الشهري (D147)
create or replace function private.teacher_plan_progress(p_month date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_from date := date_trunc('month', coalesce(p_month, current_date))::date;
  v_to date := (date_trunc('month', coalesce(p_month, current_date)) + interval '1 month')::date;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return jsonb_build_object('month', v_from, 'students', coalesce((
    select jsonb_agg(x order by x ->> 'circle', x ->> 'name') from (
      select distinct on (s.id) jsonb_build_object(
          'student_id', s.id, 'name', p.full_name, 'circle', c.name, 'circle_id', c.id,
          'plan_quarters', private.student_plan_for(s.id, v_from),
          'plan_this_month', private.student_plan_for(s.id, v_from) is not null,
          'done_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.student_id = s.id and w.kind = 'new_memorization'
                                       and w.voided_at is null and w.work_date >= v_from and w.work_date < v_to), 0)) as x
        from public.circle_teachers ct
        join public.circles c on c.id = ct.circle_id and c.active and c.type = 'hifz'
        join public.enrollments e on e.circle_id = c.id and e.status = 'active'
        join public.students s on s.id = e.student_id
        join public.profiles p on p.id = s.profile_id

       where ct.user_id = v_me and ct.valid_to is null
       order by s.id, c.name
    ) t), '[]'));
end
$$;
