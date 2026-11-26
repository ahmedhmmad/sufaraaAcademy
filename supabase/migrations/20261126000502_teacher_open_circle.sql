-- D186 (spec/79): المعلم يفتتح حلقة تحفيظ في مركزه ويضيف إليها طالباً جديداً أو طالب مركزه غير المسجَّل.
-- (1) teacher_open_circle_options: مراكز المعلم التي يملك فيها circles.teacher_open وبرامج التحفيظ المسموحة لكلٍّ منها.
-- (2) teacher_open_circle: فتح الحلقة بحقولها كاملة في معاملة واحدة، ويُعيَّن الفاعل معلمها الرئيسي، ويُشعَر مشرفو المركز.
--     لا يمر بـ upsert_circle وأخواتها لأنها تشترط circles.manage، فيكرر قيودها نفسها هنا (النوع، البرامج النشطة، الأيام 1..7، الانعقاد).
-- (3) teacher_find_student: بحث بمطابقة تامة لرقم الهوية (بصمته من خادم التطبيق، أو اسم الدخول = رقم الهوية D170/D183)
--     في مركز الحلقة فقط، ويعيد الحد الأدنى؛ ومن في حلقة نشطة لا يُعاد عنه إلا السبب (يُنقل بطلب نقل D154).
-- (4) enroll_student: يتسع شرط المعلم من «لا تسجيل له قط» (D147) إلى «لا تسجيل نشط له».

-- منع التكرار عند إعادة الإرسال (شبكة التطبيق)
alter table public.circles add column client_op_id uuid;
create unique index circles_client_op on public.circles (created_by, client_op_id) where client_op_id is not null;

-- ---------------------------------------------------------------- (1) الخيارات
create function private.teacher_open_circle_options() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id, 'name', c.name,
             'programs', coalesce((
               select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'gender', g.gender, 'capacity', g.capacity,
                                                   'delivery_mode', g.delivery_mode) order by g.name)
               from public.center_programs cp join public.programs g on g.id = cp.program_id
               where cp.center_id = c.id and g.active and g.type = 'hifz'), '[]'::jsonb))
           order by c.name)
    from public.centers c
    where c.active
      and exists (select 1 from public.center_memberships m where m.user_id = v_actor and m.center_id = c.id and m.active)
      and private.has_permission('circles.teacher_open', c.id, 'hifz')), '[]'::jsonb);
end
$$;

create function public.teacher_open_circle_options() returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.teacher_open_circle_options() $$;

-- ---------------------------------------------------------------- (2) الفتح
create function private.teacher_open_circle(
  p_center uuid, p_name text, p_program uuid, p_gender text, p_level text, p_capacity int,
  p_programs text[], p_weekdays int[], p_delivery_mode text, p_location text, p_meeting_link text, p_client_op_id uuid
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  g public.programs;
  c public.circles;
  v_from date;
  d int;
  v_teacher text;
begin
  if p_client_op_id is not null then
    select * into c from public.circles where created_by = v_actor and client_op_id = p_client_op_id;
    if found then return jsonb_build_object('id', c.id, 'name', c.name, 'center_id', c.center_id); end if;
  end if;
  if p_center is null or not exists (select 1 from public.centers where id = p_center and active) then
    perform private.raise_error('not_found');
  end if;
  perform private.require_perm('circles.teacher_open', p_center, 'hifz');
  -- المعلم معلم في هذا المركز (لا منحة فردية تفتح باسم غير معلم)
  if not exists (select 1 from public.center_memberships m where m.user_id = v_actor and m.center_id = p_center and m.active and m.role = 'teacher') then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.teacher_open', 'reason', 'not_a_teacher_in_center'));
  end if;

  -- برنامج الكتالوج اختياري؛ إن أُرسل فبرنامج تحفيظ نشط مسموح للمركز (كمسار مشرف المركز)
  if p_program is not null then
    select * into g from public.programs where id = p_program;
    if not found then perform private.raise_error('not_found'); end if;
    if not g.active or g.type <> 'hifz' then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_inactive'));
    end if;
    if not exists (select 1 from public.center_programs cp where cp.center_id = p_center and cp.program_id = p_program) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'program_not_allowed_for_center'));
    end if;
  end if;

  if p_name is null or char_length(btrim(p_name)) < 2
     or coalesce(p_gender, 'mixed') not in ('m', 'f', 'mixed')
     or (p_capacity is not null and p_capacity not between 1 and 500)
     or p_programs is null or cardinality(p_programs) = 0
     -- برامج التحفيظ النشطة من قائمتها (D128)، كما يعرضها نموذج «برامج الحلقة»
     or exists (select 1 from unnest(p_programs) x where not exists (select 1 from public.hifz_programs h where h.code = x and h.active))
     or coalesce(p_delivery_mode, 'in_person') not in ('in_person', 'online', 'hybrid')
     or (p_weekdays is not null and exists (select 1 from unnest(p_weekdays) w where w is null or w not between 1 and 7)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'gender', 'capacity', 'programs', 'delivery_mode', 'weekdays')));
  end if;

  begin
    insert into public.circles (center_id, name, type, gender, level, capacity, programs, delivery_mode, location, meeting_link,
                                program_id, age_group, curriculum, client_op_id)
    values (p_center, btrim(p_name), 'hifz', coalesce(p_gender, g.gender, 'mixed'), nullif(btrim(p_level), ''),
            coalesce(p_capacity, g.capacity), (select array_agg(distinct x order by x) from unnest(p_programs) x),
            coalesce(p_delivery_mode, 'in_person'), nullif(btrim(p_location), ''), nullif(btrim(p_meeting_link), ''),
            g.id, g.age_group, g.curriculum, p_client_op_id)
    returning * into c;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
    when check_violation or not_null_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'capacity', 'location', 'meeting_link')));
  end;

  insert into public.circle_teachers (circle_id, user_id, kind, valid_from)
  values (c.id, v_actor, 'main', private.center_today(p_center));

  v_from := private.center_today(p_center);
  foreach d in array (select coalesce(array_agg(distinct w), '{}') from unnest(coalesce(p_weekdays, '{}')) w) loop
    insert into public.circle_schedule_slots (circle_id, weekday, valid_from) values (c.id, d, v_from);
  end loop;

  select full_name into v_teacher from public.profiles where id = v_actor;
  perform private.notify_permitted('circles.manage', p_center, 'hifz', 'circle_opened_by_teacher',
    'حلقة تحفيظ جديدة', coalesce(v_teacher, 'معلم') || ' افتتح حلقة «' || c.name || '»',
    '/circles/' || c.id, 'circle', c.id);

  return jsonb_build_object('id', c.id, 'name', c.name, 'center_id', c.center_id);
end
$$;

create function public.teacher_open_circle(
  p_center uuid, p_name text, p_program uuid default null, p_gender text default null, p_level text default null,
  p_capacity int default null, p_programs text[] default array['hifz'], p_weekdays int[] default null,
  p_delivery_mode text default null, p_location text default null, p_meeting_link text default null, p_client_op_id uuid default null
) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.teacher_open_circle(p_center, p_name, p_program, p_gender, p_level, p_capacity, p_programs, p_weekdays,
                                         p_delivery_mode, p_location, p_meeting_link, p_client_op_id) $$;

-- ---------------------------------------------------------------- (3) البحث برقم الهوية
create function private.teacher_find_student(p_circle uuid, p_username text, p_hash text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
  s record;
  v_last record;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('students.teacher_edit', p_circle);
  if coalesce(btrim(p_username), '') = '' and coalesce(p_hash, '') = '' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;

  select st.id, st.status, p.full_name, p.gender into s
  from public.students st join public.profiles p on p.id = st.profile_id
  where st.home_center_id = c.center_id
    and ((p_hash is not null and p.national_id_hash = p_hash) or (nullif(btrim(p_username), '') is not null and p.username = btrim(p_username)))
  limit 1;
  if not found then return jsonb_build_object('found', false); end if;

  if exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = 'active') then
    return jsonb_build_object('found', false, 'reason',
      case when exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = p_circle and e.status = 'active')
           then 'already_in_circle' else 'in_other_circle' end);
  end if;
  if s.status <> 'active' then return jsonb_build_object('found', false, 'reason', 'student_inactive'); end if;

  select ci.name, e.end_date into v_last
  from public.enrollments e join public.circles ci on ci.id = e.circle_id
  where e.student_id = s.id order by e.end_date desc nulls last limit 1;

  return jsonb_build_object('found', true, 'student', jsonb_build_object(
    'id', s.id, 'full_name', s.full_name, 'gender', s.gender,
    'last_circle', v_last.name, 'ended_on', v_last.end_date));
end
$$;

create function public.teacher_find_student(p_circle uuid, p_username text default null, p_hash text default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.teacher_find_student(p_circle, p_username, p_hash) $$;

-- ---------------------------------------------------------------- (4) التسجيل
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
  -- D147/D186: معلم الحلقة يسجّل فيها طالباً من مركزها ليس له تسجيل نشط في أي حلقة (جديد أو منتهٍ تسجيله)؛
  -- ومن في حلقة نشطة يُنقل بطلب نقل (D154)
  if not (private.has_circle_perm('students.teacher_edit', p_circle)
          and exists (select 1 from public.students s where s.id = p_student and s.home_center_id = c.center_id and s.status = 'active')
          and not exists (select 1 from public.enrollments x where x.student_id = p_student and x.status = 'active')) then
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

revoke all on function private.teacher_open_circle_options(), private.teacher_find_student(uuid, text, text),
  private.teacher_open_circle(uuid, text, uuid, text, text, int, text[], int[], text, text, text, uuid) from public, anon;
grant execute on function private.teacher_open_circle_options(), private.teacher_find_student(uuid, text, text),
  private.teacher_open_circle(uuid, text, uuid, text, text, int, text[], int[], text, text, text, uuid) to authenticated;
revoke all on function public.teacher_open_circle_options(), public.teacher_find_student(uuid, text, text),
  public.teacher_open_circle(uuid, text, uuid, text, text, int, text[], int[], text, text, text, uuid) from public, anon;
grant execute on function public.teacher_open_circle_options(), public.teacher_find_student(uuid, text, text),
  public.teacher_open_circle(uuid, text, uuid, text, text, int, text[], int[], text, text, text, uuid) to authenticated;
