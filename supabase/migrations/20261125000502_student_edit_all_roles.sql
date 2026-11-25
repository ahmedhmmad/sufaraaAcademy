-- D173 (spec/71 م-1، بطلب المالك 2026-11-25؛ يعدّل D78 وD148 وD159):
-- (1) تعديل بيانات الطالب بصلاحية students.edit، وحفظه (الاتجاه والبداية وآخر موضع والأجزاء) بصلاحية students.edit_progress،
--     ممنوحتين افتراضياً لكل أدوار الطاقم في نطاقها (الملف المولَّد 20261125000501) وتُسحبان من «الصلاحيات».
-- (2) دالة حفظ واحدة لكل الأدوار (save_student)؛ teacher_save_student تبقى غلافاً لها (التطبيق 0.5.0 يستدعيها).
-- (3) لا قفل للاتجاه بإتمام الجزء (D78): تغيير الاتجاه أو البداية يمحو الإتمامات الآلية ويعيد اشتقاقها، ويبقى الختم المؤكَّد.
-- (4) «آخر موضع» يدوي يُقدَّم على الرصد الأقدم منه وعلى التقارير المستوردة في «من أين يبدأ».
-- (5) D148: المعلم يمسح الهوية ما دامت له students.edit؛ وD159: السكرتير العام يرى شاشة الطلاب افتراضياً.

-- ---------------------------------------------------------------- D159 ← D173
delete from public.role_hidden_screens where role = 'secretary' and screen = 'students';

-- ---------------------------------------------------------------- آخر موضع يدوي
create table public.student_position_marks (
  student_id uuid primary key references public.students (id),
  end_idx smallint not null check (end_idx between 1 and 6236),
  set_at timestamptz not null default now(),
  set_by uuid
);
alter table public.student_position_marks enable row level security;
alter table public.student_position_marks force row level security;
-- القراءة لمن يقرأ تقدم الطالب؛ والكتابة عبر save_student_progress وحدها
create policy student_position_marks_read on public.student_position_marks for select to authenticated
  using (private.has_student_perm('recitation.read', student_id));
grant select on public.student_position_marks to authenticated;

-- آخر آية وصلها الطالب: اليدوي إن كان أحدث من آخر رصد، وإلا آخر رصد، وإلا آخر نطاق في تقرير مستورد (بلا فحص صلاحية: للدوال الداخلية)
create function private.student_last_idx(p_student uuid) returns int
language plpgsql stable security definer set search_path = '' as $$
declare
  v_last int;
  v_last_at timestamptz;
  m public.student_position_marks;
begin
  select w.end_idx, w.created_at into v_last, v_last_at from public.student_work w
   where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.end_idx is not null
   order by w.work_date desc, w.created_at desc limit 1;
  select * into m from public.student_position_marks where student_id = p_student;
  if found and (v_last is null or m.set_at > v_last_at) then return m.end_idx; end if;
  if v_last is null then
    select q.e into v_last from private.quran_map_ranges(p_student) q where q.src = 'imported' order by q.d desc limit 1;
  end if;
  return v_last;
end
$$;

create or replace function private.next_work_start(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_dir text;
  v_start_juz int;
  v_last int;
  v_idx int;
begin
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  select sp.direction, sp.start_juz into v_dir, v_start_juz from public.student_progress sp where sp.student_id = p_student;
  -- D173: آخر موضع يدوي، أو آخر رصد، أو آخر نطاق مستورد (D161)
  v_last := private.student_last_idx(p_student);
  v_idx := coalesce(private.next_ayah_idx(v_last, coalesce(v_dir, 'asc')), private.juz_entry_idx(coalesce(v_start_juz, case when v_dir = 'desc' then 30 else 1 end), coalesce(v_dir, 'asc')));
  return jsonb_build_object('start_idx', v_idx, 'juz', private.juz_of_idx(v_idx), 'direction', coalesce(v_dir, 'asc'), 'last_end_idx', v_last);
end
$$;

-- ---------------------------------------------------------------- حفظ الطالب (كل الأدوار)
create function private.save_student(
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
  v_actor uuid := (select auth.uid());
  v_wa text := nullif(btrim(p_whatsapp), '');
  v_gp text := nullif(btrim(p_guardian_phone), '');
  v_month date;
  v_today date;
  v_birth date;
  v_first date;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('students.edit', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.edit'));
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

  -- الفارغ (null) يُبقي القائم في كل حقل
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

  -- البرنامج وتاريخ الالتحاق: تسجيله القائم في حلقة يدرّسها الفاعل إن وُجد، وإلا أحدث تسجيل قائم له
  select en.* into e from public.enrollments en
  where en.student_id = p_student and en.status = 'active'
  order by private.teaches_circle_for(v_actor, en.circle_id) desc, en.start_date desc limit 1 for update;
  if found then
    select * into c from public.circles where id = e.circle_id;
    if c.type = 'hifz' and p_program is not null and p_program is distinct from e.program then
      if not exists (select 1 from public.hifz_programs h where h.code = p_program and h.active and h.course_program_id is null) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
      end if;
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

  if p_plan_quarters is not null then
    v_month := date_trunc('month', private.center_today(s.home_center_id))::date;
    perform private.put_month_plan(p_student, v_month, p_plan_quarters);
    update public.student_details set plan_quarters = p_plan_quarters, plan_month = v_month where student_id = p_student;
  end if;
  return private.get_student_details(p_student);
end
$$;

-- غلاف للتطبيق 0.5.0 وما قبله
create or replace function private.teacher_save_student(
  p_student uuid, p_full_name text, p_gender text, p_program text, p_course_program uuid,
  p_whatsapp text, p_guardian_phone text, p_plan_quarters int,
  p_birth_date date, p_delivery_mode text, p_memorized_juz int, p_ahkam text[], p_start_date date
) returns jsonb
language sql security definer set search_path = ''
as $$ select private.save_student(p_student, p_full_name, p_gender, p_program, p_course_program, p_whatsapp, p_guardian_phone, p_plan_quarters,
  p_birth_date, p_delivery_mode, p_memorized_juz, p_ahkam, p_start_date) $$;

create function public.save_student(
  p_student uuid, p_full_name text, p_gender text, p_program text default null, p_course_program uuid default null,
  p_whatsapp text default null, p_guardian_phone text default null, p_plan_quarters int default null,
  p_birth_date date default null, p_delivery_mode text default null, p_memorized_juz int default null,
  p_ahkam text[] default null, p_start_date date default null
) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.save_student(p_student, p_full_name, p_gender, p_program, p_course_program, p_whatsapp, p_guardian_phone, p_plan_quarters,
  p_birth_date, p_delivery_mode, p_memorized_juz, p_ahkam, p_start_date) $$;
revoke all on function private.save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date),
  public.save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date) from public, anon;
grant execute on function private.save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date),
  public.save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date) to authenticated;

-- ---------------------------------------------------------------- الحفظ والاتجاه (كل الأدوار)
create function private.save_student_progress(p_student uuid, p_direction text, p_start_juz int, p_last_idx int, p_memorized_juz int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.students;
  v_old_dir text;
  v_old_start int;
  v_dir text;
  v_start int;
  v_changed boolean := false;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('students.edit_progress', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.edit_progress'));
  end if;
  select direction, start_juz into v_old_dir, v_old_start from public.student_progress where student_id = p_student;
  v_dir := coalesce(p_direction, v_old_dir, 'asc');
  v_start := coalesce(p_start_juz, v_old_start, case when v_dir = 'desc' then 30 else 1 end);
  if v_dir not in ('asc', 'desc') or v_start not between 1 and 30
     or (p_last_idx is not null and p_last_idx not between 1 and 6236)
     or (p_memorized_juz is not null and p_memorized_juz not between 0 and 30) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('direction', 'start_juz', 'last_idx', 'memorized_juz')));
  end if;

  if v_old_dir is null or v_dir <> v_old_dir or v_start <> v_old_start then
    v_changed := true;
    -- D173 (يعدّل D78): لا قفل؛ تُمحى الإتمامات الآلية وتُعاد بالبداية والاتجاه الجديدين، ويبقى الختم المؤكَّد (آخر أجزاء التسلسل القديم)
    delete from public.student_juz_completions j
     where j.student_id = p_student
       and (v_old_dir is null or private.juz_position(v_old_start, v_old_dir, j.juz) < 29);
    insert into public.student_progress (student_id, center_id, start_juz, direction, current_juz)
    values (p_student, s.home_center_id, v_start, v_dir, v_start)
    on conflict (student_id) do update set start_juz = excluded.start_juz, direction = excluded.direction;
    perform private.recompute_student_progress(p_student);
  end if;

  if p_last_idx is not null then
    insert into public.student_position_marks (student_id, end_idx, set_at, set_by)
    values (p_student, p_last_idx, now(), (select auth.uid()))
    on conflict (student_id) do update set end_idx = excluded.end_idx, set_at = excluded.set_at, set_by = excluded.set_by;
  end if;
  if p_memorized_juz is not null then
    insert into public.student_details as d (student_id, memorized_juz) values (p_student, p_memorized_juz)
    on conflict (student_id) do update set memorized_juz = excluded.memorized_juz;
  end if;

  perform audit.log('student_progress_edited', 'students', p_student::text, s.home_center_id,
                    array['direction', 'start_juz', 'last_idx', 'memorized_juz'],
                    jsonb_build_object('old_direction', v_old_dir, 'old_start_juz', v_old_start, 'direction', v_dir, 'start_juz', v_start,
                                       'last_idx', p_last_idx, 'memorized_juz', p_memorized_juz, 'recomputed', v_changed));
  return coalesce((select to_jsonb(x) from public.student_progress x where x.student_id = p_student), '{}'::jsonb)
         || jsonb_build_object('last_idx', private.student_last_idx(p_student));
end
$$;
create function public.save_student_progress(p_student uuid, p_direction text default null, p_start_juz int default null,
                                             p_last_idx int default null, p_memorized_juz int default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.save_student_progress(p_student, p_direction, p_start_juz, p_last_idx, p_memorized_juz) $$;
revoke all on function private.save_student_progress(uuid, text, int, int, int), public.save_student_progress(uuid, text, int, int, int) from public, anon;
grant execute on function private.save_student_progress(uuid, text, int, int, int), public.save_student_progress(uuid, text, int, int, int) to authenticated;

-- الدالة القديمة تمر بالجديدة (بلا قفل)، لشاشات لم تُحدَّث بعد
create or replace function private.set_student_start_juz(p_student uuid, p_juz int, p_direction text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if p_juz is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('juz', 'direction')));
  end if;
  return private.save_student_progress(p_student, p_direction, p_juz, null, null);
end
$$;

-- ما يحق للفاعل في الطالب، وموضعه الحالي (لنموذج التعديل الموحَّد)
create function private.student_edit_rights(p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'edit', private.has_student_perm('students.edit', p_student),
    'edit_progress', private.has_student_perm('students.edit_progress', p_student),
    'pii', private.has_student_perm('students.read_pii', p_student),
    'last_idx', case when private.has_student_perm('students.edit_progress', p_student)
                       or private.has_student_perm('recitation.read', p_student)
                     then private.student_last_idx(p_student) end)
$$;
create function public.student_edit_rights(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.student_edit_rights(p_student) $$;
revoke all on function private.student_edit_rights(uuid), public.student_edit_rights(uuid), private.student_last_idx(uuid) from public, anon;
grant execute on function private.student_edit_rights(uuid), public.student_edit_rights(uuid), private.student_last_idx(uuid) to authenticated;

-- ---------------------------------------------------------------- الهوية (D148 ← D173)
create or replace function private.national_id_can_write(p_actor uuid, p_person uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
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
    -- D173: من له students.edit على الطالب يكتب هويته
    return private.has_permission_for(p_actor, 'students.manage', v_student.home_center_id)
        or private.has_student_perm_for(p_actor, 'students.edit', v_student.id, null);
  end if;
  return false;
end
$$;

create or replace function private.store_national_id(p_actor uuid, p_person uuid, p_token text, p_last4 text, p_hash text) returns void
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
  -- D173 (يعدّل D148): من له students.edit يمسح الهوية أيضاً
  if p_token is null and exists (
    select 1 from public.students s where s.profile_id = p_person
      and not private.has_permission_for(p_actor, 'students.manage', s.home_center_id)
      and not private.has_student_perm_for(p_actor, 'students.edit', s.id, null)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.edit'));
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

-- ---------------------------------------------------------------- من يعدّل يرى ما يعدّله (D173)
-- students.read_pii حساسة فلا تمر بنطاق الحلقة (المعلم)، كما صُممت؛ فتُضاف students.edit إلى شرط الاطلاع في الموضعين،
-- وسحبها من «الصلاحيات» يخفي البيانات معها. يُستبدل السطر وحده من التعريف الحالي، ويُتحقق من عدد المواضع.
do $patch$
declare
  r record;
  v_def text;
  v_n int;
begin
  for r in select * from (values
    ('get_student_details', 'private.get_student_details(uuid)',
     'v_pii := private.has_student_perm(''students.read_pii'', p_student);',
     'v_pii := private.has_student_perm(''students.read_pii'', p_student) or private.has_student_perm(''students.edit'', p_student);'),
    ('national_id_can_read', 'private.national_id_can_read(uuid,uuid)',
     'private.has_student_perm_for(p_actor, ''students.read_pii'', v_student, null)',
     '(private.has_student_perm_for(p_actor, ''students.read_pii'', v_student, null) or private.has_student_perm_for(p_actor, ''students.edit'', v_student, null))')
  ) as t(fn, sig, old_text, new_text)
  loop
    v_def := pg_get_functiondef(r.sig::regprocedure);
    v_n := (length(v_def) - length(replace(v_def, r.old_text, ''))) / length(r.old_text);
    if v_n <> 1 then raise exception 'D173: % فيها % موضعاً والمتوقع 1', r.fn, v_n; end if;
    execute replace(v_def, r.old_text, r.new_text);
  end loop;
end
$patch$;

create or replace function private.student_edit_rights(p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'edit', private.has_student_perm('students.edit', p_student),
    'edit_progress', private.has_student_perm('students.edit_progress', p_student),
    'pii', private.has_student_perm('students.read_pii', p_student) or private.has_student_perm('students.edit', p_student),
    'last_idx', case when private.has_student_perm('students.edit_progress', p_student)
                       or private.has_student_perm('recitation.read', p_student)
                     then private.student_last_idx(p_student) end)
$$;

-- ---------------------------------------------------------------- التطبيق (D173): «مقفل» = بلا صلاحية تعديل الحفظ، لا «له إتمام»
-- فتنفتح الحقول في نسخ التطبيق المثبتة فوراً (تحفظ عبر set_student_start_juz التي صارت بلا قفل)، ويُرسل آخر موضع للنسخ الجديدة.
do $patch$
declare
  v_def text;
  v_old constant text := '''locked'', exists (select 1 from public.student_juz_completions jc where jc.student_id = p_student))';
  v_new constant text := '''locked'', not private.has_student_perm(''students.edit_progress'', p_student), ''last_idx'', private.student_last_idx(p_student))';
  v_n int;
begin
  v_def := pg_get_functiondef('public.teacher_app_student(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  if v_n <> 1 then raise exception 'D173: teacher_app_student فيها % موضعاً والمتوقع 1', v_n; end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;
