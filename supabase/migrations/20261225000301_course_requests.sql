-- spec/125: معلم الدورات يطلب دورة جديدة؛ تعتمد بمحرك الاعتماد العام (مشرف المركز ثم مدير قسم الدورات)،
-- وتُنشأ الدورة عند الاعتماد الأخير وحده، فلا تظهر دورة غير معتمدة في أي قائمة.

create table public.course_requests (
  id uuid primary key default gen_random_uuid(),
  center_id uuid not null references public.centers (id),
  teacher_id uuid not null references public.profiles (id),
  program_id uuid not null references public.programs (id),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  expected_students int not null check (expected_students between 1 and 500),
  start_date date not null,
  end_date date not null,
  weekdays smallint[] not null check (cardinality(weekdays) between 1 and 7 and weekdays <@ array[1, 2, 3, 4, 5, 6, 7]::smallint[]),
  start_time time not null,
  end_time time not null,
  gender text not null default 'mixed' check (gender in ('m', 'f', 'mixed')),
  delivery_mode text not null default 'in_person' check (delivery_mode in ('in_person', 'online', 'hybrid')),
  location text check (char_length(location) <= 200),
  meeting_link text check (meeting_link is null or (meeting_link ~* '^https?://\S+$' and char_length(meeting_link) <= 500)),
  status text not null default 'pending' check (status in ('pending', 'returned', 'rejected', 'approved', 'cancelled')),
  circle_id uuid references public.circles (id),
  client_op_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (end_date >= start_date),
  check (end_time > start_time)
);
create unique index course_requests_client_op on public.course_requests (teacher_id, client_op_id) where client_op_id is not null;
create index course_requests_teacher_idx on public.course_requests (teacher_id, created_at desc);
create trigger trg_audit after insert or update or delete on public.course_requests for each row execute function private.audit_row();
-- القراءة والكتابة بالدوال وحدها
alter table public.course_requests enable row level security;
alter table public.course_requests force row level security;
revoke all on public.course_requests from anon, authenticated;

-- ---------------------------------------------------------------- المسار
alter table public.workflow_definitions drop constraint workflow_definitions_entity_type_check;
alter table public.workflow_definitions add constraint workflow_definitions_entity_type_check
  check (entity_type in ('request', 'expense', 'payroll_run', 'student_reward', 'certificate', 'data_request', 'course_result', 'course_request'));

insert into public.workflow_definitions (id, entity_type, name, priority) values
  ('7f000000-0000-4000-8000-000000000125', 'course_request', 'طلب دورة من المعلم: مشرف المركز ثم مدير قسم الدورات', 0);
-- D87: خطوة المركز تُتخطى إن كان صاحب الطلب مشرفه. والخطوة الثانية تقبل معتمِد الأولى (من جمع المنصبين)، وإلا علق الطلب
insert into public.workflow_steps (definition_id, step_no, name, approver_permissions, scope, allow_same_actor_as_previous, skip_if_requester_eligible) values
  ('7f000000-0000-4000-8000-000000000125', 1, 'مشرف المركز', array['courses.request_approve:center'], 'entity_center', false, true),
  ('7f000000-0000-4000-8000-000000000125', 2, 'مدير قسم الدورات', array['courses.request_approve'], 'academy', true, false);

-- لا «إعادة إلى الخطوة السابقة» في هذا المسار
create function private.course_request_no_return_prev() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.action = 'return_prev'
     and exists (select 1 from public.workflow_instances i where i.id = new.instance_id and i.entity_type = 'course_request') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'no_previous_step'));
  end if;
  return new;
end
$$;
create trigger trg_course_request_no_return_prev before insert on public.workflow_actions
  for each row execute function private.course_request_no_return_prev();

-- ---------------------------------------------------------------- الخيارات
create function private.course_request_options() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() or not 'course' = any (private.teaching_kinds_of(v_actor)) then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id, 'name', c.name,
             'programs', coalesce((
               select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'gender', g.gender, 'capacity', g.capacity,
                                                   'delivery_mode', g.delivery_mode) order by g.name)
               from public.center_programs cp join public.programs g on g.id = cp.program_id
               where cp.center_id = c.id and g.active and g.type = 'course'), '[]'::jsonb))
           order by c.name)
    from public.centers c
    where c.active
      and exists (select 1 from public.center_memberships m where m.user_id = v_actor and m.center_id = c.id and m.active and m.role = 'teacher')
      and private.has_permission('courses.request', c.id)), '[]'::jsonb);
end
$$;

-- ---------------------------------------------------------------- الإرسال (جديد، أو معاد بعد «إعادة للتعديل»)
create function private.submit_course_request(
  p_id uuid, p_center uuid, p_program uuid, p_name text, p_expected_students int, p_start_date date, p_end_date date,
  p_weekdays int[], p_start_time time, p_end_time time, p_gender text, p_delivery_mode text, p_location text,
  p_meeting_link text, p_client_op_id uuid
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  r public.course_requests;
  g public.programs;
  v_center uuid := p_center;
  v_days smallint[];
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_id is null and p_client_op_id is not null then
    select * into r from public.course_requests where teacher_id = v_actor and client_op_id = p_client_op_id;
    if found then return jsonb_build_object('id', r.id, 'status', r.status); end if;
  end if;
  if p_id is not null then
    select * into r from public.course_requests where id = p_id and teacher_id = v_actor for update;
    if not found then perform private.raise_error('not_found'); end if;
    if r.status <> 'returned' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_request_not_returned')); end if;
    v_center := r.center_id;
  end if;

  if v_center is null or not exists (select 1 from public.centers where id = v_center and active) then
    perform private.raise_error('not_found');
  end if;
  perform private.require_perm('courses.request', v_center);
  if not exists (select 1 from public.center_memberships m where m.user_id = v_actor and m.center_id = v_center and m.active and m.role = 'teacher')
     or not 'course' = any (private.teaching_kinds_of(v_actor)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'courses.request', 'reason', 'not_course_teacher'));
  end if;

  select * into g from public.programs where id = p_program;
  if not found then perform private.raise_error('not_found'); end if;
  if not g.active or g.type <> 'course' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_inactive'));
  end if;
  if not exists (select 1 from public.center_programs cp where cp.center_id = v_center and cp.program_id = p_program) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'program_not_allowed_for_center'));
  end if;

  v_days := array(select distinct w::smallint from unnest(coalesce(p_weekdays, '{}')) w where w between 1 and 7 order by 1);
  if cardinality(v_days) = 0 or p_start_date is null or p_end_date is null or p_end_date < p_start_date or p_end_date < private.center_today(v_center)
     or p_start_time is null or p_end_time is null or p_end_time <= p_start_time
     or p_expected_students is null or p_expected_students not between 1 and 500
     or char_length(btrim(coalesce(nullif(btrim(p_name), ''), g.name))) not between 2 and 120 then
    perform private.raise_error('validation_failed',
      jsonb_build_object('fields', jsonb_build_array('name', 'expected_students', 'start_date', 'end_date', 'weekdays', 'start_time', 'end_time')));
  end if;

  begin
    if p_id is null then
      insert into public.course_requests (center_id, teacher_id, program_id, name, expected_students, start_date, end_date, weekdays,
                                          start_time, end_time, gender, delivery_mode, location, meeting_link, client_op_id)
      values (v_center, v_actor, g.id, btrim(coalesce(nullif(btrim(p_name), ''), g.name)), p_expected_students, p_start_date, p_end_date, v_days,
              p_start_time, p_end_time, coalesce(p_gender, g.gender), coalesce(p_delivery_mode, g.delivery_mode),
              nullif(btrim(p_location), ''), nullif(btrim(p_meeting_link), ''), p_client_op_id)
      returning * into r;
    else
      update public.course_requests set program_id = g.id, name = btrim(coalesce(nullif(btrim(p_name), ''), g.name)),
        expected_students = p_expected_students, start_date = p_start_date, end_date = p_end_date, weekdays = v_days,
        start_time = p_start_time, end_time = p_end_time, gender = coalesce(p_gender, g.gender),
        delivery_mode = coalesce(p_delivery_mode, g.delivery_mode), location = nullif(btrim(p_location), ''),
        meeting_link = nullif(btrim(p_meeting_link), ''), status = 'pending', updated_at = now()
      where id = r.id returning * into r;
    end if;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'location', 'meeting_link')));
  end;

  perform private.start_workflow('course_request', r.id, r.center_id, v_actor);
  return jsonb_build_object('id', r.id, 'status', r.status);
end
$$;

create function private.cancel_course_request(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.course_requests;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  -- ترتيب القفل نفسه في act_on_approval: المسار ثم الطلب
  perform 1 from public.workflow_instances where entity_type = 'course_request' and entity_id = p_id for update;
  select * into r from public.course_requests where id = p_id and teacher_id = (select auth.uid()) for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status not in ('pending', 'returned') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_request_closed'));
  end if;
  update public.workflow_instances set status = 'cancelled', version = version + 1, updated_at = now()
   where entity_type = 'course_request' and entity_id = p_id and status in ('in_progress', 'returned');
  update public.course_requests set status = 'cancelled', updated_at = now() where id = p_id;
  return jsonb_build_object('id', p_id, 'status', 'cancelled');
end
$$;

-- ---------------------------------------------------------------- القرار
create function private.course_request_outcome(p_id uuid, p_outcome text, p_actor uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  r public.course_requests;
  g public.programs;
  c public.circles;
  v_from date;
  d smallint;
  v_teacher text;
  v_center text;
begin
  select * into r from public.course_requests where id = p_id for update;
  if not found or r.status <> 'pending' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_request_closed')); end if;
  if p_outcome <> 'approved' then
    update public.course_requests set status = p_outcome, updated_at = now() where id = p_id;
    return;
  end if;

  -- تعذّر الإنشاء يُفشل الاعتماد برسالته ويبقى الطلب معلَّقاً (المعاملة كلها تُلغى)
  if not exists (select 1 from public.center_memberships m join public.profiles p on p.id = m.user_id
                  where m.user_id = r.teacher_id and m.center_id = r.center_id and m.active and m.role = 'teacher' and p.active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_request_teacher_left'));
  end if;
  select * into g from public.programs where id = r.program_id;
  if not g.active then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_inactive')); end if;
  if not exists (select 1 from public.centers where id = r.center_id and active) then perform private.raise_error('not_found'); end if;
  if r.end_date < private.center_today(r.center_id) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_request_ended'));
  end if;

  insert into public.circles (center_id, name, type, gender, capacity, delivery_mode, location, meeting_link,
                              program_id, age_group, curriculum, start_date, plan_end_date)
  values (r.center_id, r.name, 'course', r.gender, r.expected_students, r.delivery_mode, r.location, r.meeting_link,
          g.id, g.age_group, g.curriculum, r.start_date, r.end_date)
  returning * into c;
  insert into public.courses (circle_id, title, start_date, end_date) values (c.id, r.name, r.start_date, r.end_date);
  v_from := greatest(r.start_date, private.center_today(r.center_id));
  foreach d in array r.weekdays loop
    insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
    values (c.id, d, v_from, r.start_time, r.end_time);
  end loop;
  insert into public.circle_teachers (circle_id, user_id, kind, valid_from)
  values (c.id, r.teacher_id, 'main', private.center_today(r.center_id));
  update public.course_requests set status = 'approved', circle_id = c.id, updated_at = now() where id = p_id;

  select full_name into v_teacher from public.profiles where id = r.teacher_id;
  select name into v_center from public.centers where id = r.center_id;
  perform private.notify(u.user_id, 'course_request_approved', 'اعتُمدت دورة جديدة',
            r.name || ' · ' || v_center || ' · المعلم: ' || coalesce(v_teacher, ''), '/course-requests/' || r.id, 'course_request', r.id)
     from public.user_global_roles u where u.role = 'academy_director' and u.user_id is distinct from p_actor;
end
$$;

-- من يقرأ الطلب: صاحبه، ومعتمِداه، وإدارة الحلقات، ومن يعتمد المصعَّد
create function private.can_see_course_request(p_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.course_requests r where r.id = p_id and (
      r.teacher_id = (select auth.uid())
      or private.has_permission('courses.request_approve:center', r.center_id)
      or private.has_permission('courses.request_approve', null)
      or private.has_permission('circles.manage', r.center_id, 'course')
      or private.has_permission('approvals.escalated', null)))
$$;

-- توسيع خطافات المحرك مع إبقاء فروعها
do $patch$
declare v_def text; v_new text;
begin
  v_def := pg_get_functiondef('private.workflow_outcome(text,uuid,text,uuid,text)'::regprocedure);
  v_new := replace(v_def, 'if p_entity_type <> ''request'' then return; end if;',
    'if p_entity_type = ''course_request'' then
    perform private.course_request_outcome(p_entity_id, p_outcome, p_actor);
    return;
  end if;
  if p_entity_type <> ''request'' then return; end if;');
  if v_new = v_def then raise exception 'patch workflow_outcome'; end if;
  execute v_new;

  v_def := pg_get_functiondef('private.workflow_entity_visible(text,uuid)'::regprocedure);
  v_new := replace(v_def, 'else false end', 'when ''course_request'' then private.can_see_course_request(p_entity_id)
    else false end');
  if v_new = v_def then raise exception 'patch workflow_entity_visible'; end if;
  execute v_new;

  v_def := pg_get_functiondef('private.workflow_entity_label(text,uuid)'::regprocedure);
  v_new := replace(v_def, 'else ''{}''::jsonb end', 'when ''course_request'' then (select jsonb_build_object(''number'', '''', ''title'', q.name, ''center'', ce.name,
                                   ''requester'', p.full_name, ''kind'', ''طلب دورة'', ''link'', ''/course-requests/'' || q.id)
                              from public.course_requests q join public.centers ce on ce.id = q.center_id
                              join public.profiles p on p.id = q.teacher_id where q.id = p_entity_id)
    else ''{}''::jsonb end');
  if v_new = v_def then raise exception 'patch workflow_entity_label'; end if;
  execute v_new;
end
$patch$;

create function private.course_request_json(r public.course_requests) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select to_jsonb(r) - 'client_op_id' || jsonb_build_object(
    'center', (select name from public.centers where id = r.center_id),
    'program', (select name from public.programs where id = r.program_id),
    'teacher', (select full_name from public.profiles where id = r.teacher_id),
    'workflow', (
      select jsonb_build_object('id', i.id, 'status', i.status, 'step_no', i.current_step, 'version', i.version,
               'step_name', private.workflow_current_step(i) ->> 'name',
               'can_act', private.workflow_actor_mode(i, (select auth.uid()), (select auth.jwt() ->> 'aal')) is not null,
               'actions', coalesce((select jsonb_agg(jsonb_build_object('action', a.action, 'comment', a.comment, 'at', a.at,
                                                                        'actor', p.full_name) order by a.at)
                                      from public.workflow_actions a join public.profiles p on p.id = a.actor_id
                                     where a.instance_id = i.id), '[]'::jsonb))
        from public.workflow_instances i where i.entity_type = 'course_request' and i.entity_id = r.id
       order by i.created_at desc limit 1))
$$;

create function private.get_course_request(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare r public.course_requests;
begin
  if not private.can_see_course_request(p_id) then perform private.raise_error('not_found'); end if;
  select * into r from public.course_requests where id = p_id;
  return private.course_request_json(r);
end
$$;

create function private.my_course_requests() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(private.course_request_json(r) order by r.created_at desc), '[]'::jsonb)
    from public.course_requests r where r.teacher_id = (select auth.uid()) and private.current_user_active()
$$;

create function public.course_request_options() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.course_request_options() $$;
create function public.submit_course_request(
  p_center uuid, p_program uuid, p_expected_students int, p_start_date date, p_end_date date, p_weekdays int[],
  p_start_time time, p_end_time time, p_name text default null, p_gender text default null, p_delivery_mode text default null,
  p_location text default null, p_meeting_link text default null, p_client_op_id uuid default null, p_id uuid default null
) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.submit_course_request(p_id, p_center, p_program, p_name, p_expected_students, p_start_date, p_end_date,
  p_weekdays, p_start_time, p_end_time, p_gender, p_delivery_mode, p_location, p_meeting_link, p_client_op_id) $$;
create function public.cancel_course_request(p_id uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.cancel_course_request(p_id) $$;
create function public.get_course_request(p_id uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_course_request(p_id) $$;
create function public.my_course_requests() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_course_requests() $$;

revoke all on function private.course_request_no_return_prev(), private.course_request_outcome(uuid, text, uuid),
  private.can_see_course_request(uuid), private.course_request_json(public.course_requests) from public, anon, authenticated;
revoke all on function private.course_request_options(),
  private.submit_course_request(uuid, uuid, uuid, text, int, date, date, int[], time, time, text, text, text, text, uuid),
  private.cancel_course_request(uuid), private.get_course_request(uuid), private.my_course_requests(),
  public.course_request_options(),
  public.submit_course_request(uuid, uuid, int, date, date, int[], time, time, text, text, text, text, text, uuid, uuid),
  public.cancel_course_request(uuid), public.get_course_request(uuid), public.my_course_requests() from public, anon;
grant execute on function private.course_request_options(),
  private.submit_course_request(uuid, uuid, uuid, text, int, date, date, int[], time, time, text, text, text, text, uuid),
  private.cancel_course_request(uuid), private.get_course_request(uuid), private.my_course_requests(),
  public.course_request_options(),
  public.submit_course_request(uuid, uuid, int, date, date, int[], time, time, text, text, text, text, text, uuid, uuid),
  public.cancel_course_request(uuid), public.get_course_request(uuid), public.my_course_requests() to authenticated;
notify pgrst, 'reload schema';
