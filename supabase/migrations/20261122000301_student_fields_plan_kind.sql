-- D148 (spec/61، بطلب المالك 2026-11-22): حقول الطالب في شاشة المعلم، ومنع تكرار رقم الهوية،
-- وقياس الخطة بنوع عمل برنامج الطالب (حفظ جديد، أو قراءة، أو تثبيت).

-- ── منع تكرار الهوية: بصمة مفتاحية يحسبها خادم التطبيق وحده (D29)، فريدة لكل نوع حساب ──
-- العمود لا يُمنح لـ authenticated (منح profiles بقائمة أعمدة)
alter table public.profiles add column national_id_hash text check (national_id_hash ~ '^[0-9a-f]{64}$');
create unique index profiles_national_id_hash_key on public.profiles (account_kind, national_id_hash) where national_id_hash is not null;

create or replace function private.national_id_can_write(p_actor uuid, p_person uuid) returns boolean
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
    if not found then return false; end if;
    -- D148: معلم الطالب يكتب هويته (ولا يقرؤها كاملة: national_id_can_read كما هي)
    return private.has_permission_for(p_actor, 'students.manage', v_student.home_center_id)
        or private.has_student_perm_for(p_actor, 'students.teacher_edit', v_student.id, null);
  end if;
  return false;
end
$$;

drop function public.admin_store_national_id(uuid, uuid, text, text);
drop function private.store_national_id(uuid, uuid, text, text);
create function private.store_national_id(p_actor uuid, p_person uuid, p_token text, p_last4 text, p_hash text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.national_id_can_write(p_actor, p_person) then perform private.raise_error('forbidden'); end if;
  if (p_token is null) <> (p_last4 is null) or (p_token is not null and (p_token !~ '^v1:' or p_last4 !~ '^[0-9A-Z]{1,4}$')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;
  if (p_token is null) <> (p_hash is null) or p_hash !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;
  -- D148: المعلم يكتب ولا يمسح
  if p_token is null and exists (
    select 1 from public.students s where s.profile_id = p_person
      and not private.has_permission_for(p_actor, 'students.manage', s.home_center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.manage'));
  end if;
  perform private.act_as(p_actor);
  begin
    update public.profiles set national_id_enc = convert_to(p_token, 'UTF8'), national_id_last4 = p_last4, national_id_hash = p_hash where id = p_person;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'national_id_taken'));
  end;
  perform audit.log(case when p_token is null then 'national_id_cleared' else 'national_id_set' end, 'profiles', p_person::text, null, array['national_id_enc'], '{}'::jsonb);
end
$$;

create function public.admin_store_national_id(p_actor uuid, p_person uuid, p_token text, p_last4 text, p_hash text) returns void
language sql security invoker set search_path = '' as $$ select private.store_national_id(p_actor, p_person, p_token, p_last4, p_hash) $$;
revoke all on function private.store_national_id(uuid, uuid, text, text, text), public.admin_store_national_id(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function private.store_national_id(uuid, uuid, text, text, text), public.admin_store_national_id(uuid, uuid, text, text, text) to service_role;

-- ── قياس الخطة ──
-- نوع عمل خطة الطالب من تسجيله القائم: التحفيظ مقدَّم على الدورة، والدورة بلا كتاب لا تُقاس
create function private.student_plan_kind(p_student uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select x.kind from (
    select c.type, e.start_date, e.id,
           case private.program_measure(e.program)
             when 'book' then 'reading'
             when 'pages' then case when c.type = 'hifz' then 'tathbeet' end
             else case when c.type = 'hifz' then 'new_memorization' end
           end as kind
      from public.enrollments e join public.circles c on c.id = e.circle_id and c.active
     where e.student_id = p_student and e.status = 'active'
  ) x
  where x.kind is not null
  order by (x.type = 'hifz') desc, x.start_date desc, x.id
  limit 1
$$;

create function private.student_plan_done(p_student uuid, p_month date) returns numeric
language sql stable security definer set search_path = ''
as $$
  select coalesce(sum(w.quarters), 0) from public.student_work w
   where w.student_id = p_student and w.voided_at is null
     and w.kind = coalesce(private.student_plan_kind(p_student), 'new_memorization')
     and w.work_date >= date_trunc('month', p_month)::date
     and w.work_date < (date_trunc('month', p_month) + interval '1 month')::date
$$;
revoke all on function private.student_plan_kind(uuid), private.student_plan_done(uuid, date) from public, anon, authenticated;

create or replace function private.teacher_plan_alerts(p_circle uuid) returns jsonb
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
        join public.circles c on c.id = ct.circle_id and c.active
        join public.enrollments e on e.circle_id = c.id and e.status = 'active'
        join public.students s on s.id = e.student_id and s.status = 'active'
        join public.profiles p on p.id = s.profile_id
        cross join lateral (select private.center_today(c.center_id) as today) d0
        cross join lateral (select d0.today, date_trunc('month', d0.today)::date as m0,
                                   (date_trunc('month', d0.today) + interval '1 month')::date as m1) t
        cross join lateral (select private.student_plan_for(s.id, t.m0) as q) pl
        cross join lateral (select private.student_plan_done(s.id, t.m0) as q) dn
       where private.student_plan_kind(s.id) is not null and (c.type = 'hifz' or private.program_measure(e.program) = 'book')
         and ct.user_id = v_me and ct.valid_to is null and (p_circle is null or c.id = p_circle)
       order by s.id, c.name
    ) z), '[]'::jsonb);
end
$$;

create or replace function private.teacher_plan_progress(p_month date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_from date := date_trunc('month', coalesce(p_month, current_date))::date;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return jsonb_build_object('month', v_from, 'students', coalesce((
    select jsonb_agg(x order by x ->> 'circle', x ->> 'name') from (
      select distinct on (s.id) jsonb_build_object(
          'student_id', s.id, 'name', p.full_name, 'circle', c.name, 'circle_id', c.id,
          'plan_quarters', private.student_plan_for(s.id, v_from),
          'plan_this_month', private.student_plan_for(s.id, v_from) is not null,
          'done_quarters', private.student_plan_done(s.id, v_from)) as x
        from public.circle_teachers ct
        join public.circles c on c.id = ct.circle_id and c.active
        join public.enrollments e on e.circle_id = c.id and e.status = 'active'
        join public.students s on s.id = e.student_id
        join public.profiles p on p.id = s.profile_id

       where ct.user_id = v_me and ct.valid_to is null and (c.type = 'hifz' or private.program_measure(e.program) = 'book')
       order by s.id, c.name
    ) t), '[]'));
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
    'guardian_phone', case when v_pii then d.guardian_phone else null end,
    'whatsapp_last4', right(d.whatsapp, 4), 'guardian_phone_last4', right(d.guardian_phone, 4),
    'pii', v_pii,
    'curriculum', d.curriculum, 'delivery_mode', d.delivery_mode, 'memorized_juz', d.memorized_juz,
    'plan_quarters', d.plan_quarters, 'plan_month', d.plan_month, 'ahkam_courses', coalesce(d.ahkam_courses, '{}'),
    'birth_set', pr.birth_date is not null,
    'plan_kind', private.student_plan_kind(p_student),
    'plan_done', private.student_plan_done(p_student, private.center_today(s.home_center_id)),
    'month_plan', private.student_plan_for(p_student, private.center_today(s.home_center_id)));
end
$$;

-- ── حفظ المعلم ──
drop function public.teacher_save_student(uuid, text, text, text, uuid, text, text, int);
drop function private.teacher_save_student(uuid, text, text, text, uuid, text, text, int);
create function private.teacher_save_student(
  p_student uuid, p_full_name text, p_gender text, p_program text, p_course_program uuid,
  p_whatsapp text, p_guardian_phone text, p_plan_quarters int,
  p_birth_date date, p_delivery_mode text, p_memorized_juz int, p_ahkam text[], p_start_date date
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
  v_today date;
  v_birth date;
  v_first date;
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

  v_today := private.center_today(s.home_center_id);
  if (p_birth_date is not null and (p_birth_date < date '1900-01-01' or p_birth_date >= v_today))
     or (p_delivery_mode is not null and p_delivery_mode not in ('in_person', 'online'))
     or (p_memorized_juz is not null and p_memorized_juz not between 0 and 30)
     or (p_ahkam is not null and not p_ahkam <@ array['arabic_reading', 'qualifying', 'advanced', 'sanad_qualification', 'sanad', 'qiraat']) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('birth_date', 'delivery_mode', 'memorized_juz', 'ahkam_courses')));
  end if;

  -- D148: الفارغ (null) يُبقي القائم في كل حقل؛ المعلم لا يقرأ الميلاد فلا يمسحه
  update public.profiles set full_name = btrim(p_full_name), gender = p_gender, birth_date = coalesce(p_birth_date, birth_date)
  where id = s.profile_id returning birth_date into v_birth;
  begin
    insert into public.student_details as d (student_id, whatsapp, guardian_phone, delivery_mode, memorized_juz, ahkam_courses)
    values (p_student, v_wa, v_gp, p_delivery_mode, p_memorized_juz, coalesce(p_ahkam, '{}'))
    on conflict (student_id) do update set whatsapp = coalesce(v_wa, d.whatsapp), guardian_phone = coalesce(v_gp, d.guardian_phone),
      delivery_mode = coalesce(p_delivery_mode, d.delivery_mode), memorized_juz = coalesce(p_memorized_juz, d.memorized_juz),
      ahkam_courses = coalesce(p_ahkam, d.ahkam_courses);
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
    -- D148: تاريخ الالتحاق بحلقة المعلم: لا مستقبل، ولا قبل الميلاد، ولا بعد أول سجل له فيها (فلا يخرج سجل عن مدة تسجيله)
    if p_start_date is not null and p_start_date is distinct from e.start_date then
      select least(
        (select min(w.work_date) from public.student_work w where w.student_id = p_student and w.circle_id = e.circle_id and w.voided_at is null and w.work_date >= e.start_date),
        (select min(a.work_date) from public.student_attendance a where a.student_id = p_student and a.circle_id = e.circle_id and a.work_date >= e.start_date)) into v_first;
      if p_start_date > v_today or p_start_date < date '1990-01-01' or p_start_date < v_birth or p_start_date > v_first then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date')));
      end if;
      update public.enrollments set start_date = p_start_date where id = e.id;
    end if;
  elsif p_start_date is not null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date')));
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

create function public.teacher_save_student(
  p_student uuid, p_full_name text, p_gender text, p_program text default null, p_course_program uuid default null,
  p_whatsapp text default null, p_guardian_phone text default null, p_plan_quarters int default null,
  p_birth_date date default null, p_delivery_mode text default null, p_memorized_juz int default null,
  p_ahkam text[] default null, p_start_date date default null
) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.teacher_save_student(p_student, p_full_name, p_gender, p_program, p_course_program, p_whatsapp, p_guardian_phone, p_plan_quarters,
  p_birth_date, p_delivery_mode, p_memorized_juz, p_ahkam, p_start_date) $$;
revoke all on function private.teacher_save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date), public.teacher_save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date) from public, anon;
grant execute on function private.teacher_save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date), public.teacher_save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date) to authenticated;
