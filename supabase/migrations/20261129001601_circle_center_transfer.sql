-- نقل حلقة تحفيظ إلى مركز آخر بالنسخ والنقل (spec/90، بطلب المالك 2026-11-29).
-- مركز الحلقة وسجلاتها ثابتة (circles_immutable وtrg_center_id)، فتُنشأ في المركز الجديد حلقة بخصائصها،
-- ويُسند إليها معلمها (ويُنقل معها إن كان ما زال في المركز القديم: transfer_staff، D103 (3))، وينتقل إليها طلابها
-- النشطون عدا المستثنين (تسجيل «منقول» وتسجيل جديد، ومركزهم الأساسي يصير الجديد)، ويبقى تاريخ الحلقة القديمة بمركزها.
-- تسجيلات الطالب الأخرى في المركز القديم تبقى (بخلاف D154، بقرار المالك)، والاختبارات والفعاليات لا تُنقل.
-- الصلاحية: enrollments.cross_center (الإدارة) وcircles.manage للتحفيظ في المركز الجديد. الدورات خارج النطاق (spec/90 §9).

alter table public.circles add column transferred_from uuid references public.circles (id);
create unique index circles_transferred_from_key on public.circles (transferred_from) where transferred_from is not null;

-- ---------------------------------------------------------------- القراءة: الربط والمعاينة
-- لمن يقرأ الحلقة: «منقولة من/إلى». ولمن يملك النقل: المراكز الممكنة، ومع p_to_center معاينة ما سيتغير.
create function private.circle_center_transfer_info(p_circle uuid, p_to_center uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare c public.circles; v_can boolean; v_teacher uuid; v_out jsonb; v_prev jsonb; v_next jsonb;
begin
  select * into c from public.circles where id = p_circle;
  if not found or not private.current_user_active() or not private.has_circle_perm('circles.read', p_circle) then return null; end if;

  select jsonb_build_object('id', o.id, 'name', o.name, 'center', ce.name, 'at', c.created_at) into v_prev
    from public.circles o join public.centers ce on ce.id = o.center_id where o.id = c.transferred_from;
  select jsonb_build_object('id', n.id, 'name', n.name, 'center', ce.name, 'at', n.created_at) into v_next
    from public.circles n join public.centers ce on ce.id = n.center_id where n.transferred_from = c.id;

  v_can := c.type = 'hifz' and c.active and c.archived_at is null
           and private.has_permission('enrollments.cross_center', c.center_id);
  v_out := jsonb_build_object('from', v_prev, 'to', v_next, 'can', v_can,
    'centers', case when v_can then coalesce((select jsonb_agg(jsonb_build_object('id', ce.id, 'name', ce.name) order by ce.name)
                 from public.centers ce where ce.active and ce.id <> c.center_id and private.has_permission('circles.manage', ce.id, 'hifz')), '[]'::jsonb)
               else '[]'::jsonb end);
  if not v_can or p_to_center is null or p_to_center = c.center_id then return v_out; end if;

  -- آخر معلم رئيسي للحلقة، ولو انتهى إسناده بنقله
  select t.user_id into v_teacher from public.circle_teachers t
   where t.circle_id = c.id and t.kind = 'main' order by t.valid_to is null desc, t.valid_to desc, t.valid_from desc limit 1;

  return v_out || jsonb_build_object('preview', jsonb_build_object(
    'teacher', case when v_teacher is null then null else (
      select jsonb_build_object('id', p.id, 'name', p.full_name,
        'in_target', exists (select 1 from public.center_memberships m where m.user_id = p.id and m.center_id = p_to_center and m.role = 'teacher' and m.active),
        'in_source', exists (select 1 from public.center_memberships m where m.user_id = p.id and m.center_id = c.center_id and m.role = 'teacher' and m.active),
        'is_supervisor', exists (select 1 from public.center_memberships m where m.user_id = p.id and m.center_id = c.center_id and m.role = 'center_supervisor' and m.active),
        -- ما سيُفكّ منه في المركز القديم إن نُقل مع الحلقة
        'releases', coalesce((select jsonb_agg(o.name order by o.name) from public.circle_teachers t join public.circles o on o.id = t.circle_id
                               where t.user_id = p.id and t.valid_to is null and o.center_id = c.center_id and o.id <> c.id), '[]'::jsonb))
      from public.profiles p where p.id = v_teacher) end,
    'teachers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name)
                   from public.center_memberships m join public.profiles p on p.id = m.user_id
                  where m.center_id = p_to_center and m.role = 'teacher' and m.active and p.active), '[]'::jsonb),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', p.full_name, 'active', s.status = 'active',
        'others', coalesce((select jsonb_agg(o.name order by o.name) from public.enrollments x join public.circles o on o.id = x.circle_id
                             where x.student_id = s.id and x.status = 'active' and x.circle_id <> c.id), '[]'::jsonb)) order by p.full_name)
       from public.enrollments e join public.students s on s.id = e.student_id join public.profiles p on p.id = s.profile_id
      where e.circle_id = c.id and e.status = 'active'), '[]'::jsonb),
    'name_taken', exists (select 1 from public.circles o where o.center_id = p_to_center and o.type = 'hifz' and o.name = c.name),
    'exams', (select count(*) from public.exams x where x.circle_id = c.id and x.status not in ('approved', 'cancelled')),
    'activities', (select count(*) from public.circle_activities a where a.circle_id = c.id and a.status in ('draft', 'submitted', 'approved', 'returned', 'done_teacher')),
    'transfer_requests', (select count(*) from public.transfer_requests r where (r.from_circle_id = c.id or r.to_circle_id = c.id) and r.status in ('pending', 'pending_target'))));
end
$$;

-- ---------------------------------------------------------------- التنفيذ (عملية واحدة)
create function private.transfer_circle_to_center(p_circle uuid, p_to_center uuid, p_teacher uuid, p_exclude uuid[], p_name text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles; n public.circles; e record; v_me uuid := (select auth.uid());
  v_teacher uuid; v_teacher_moved boolean := false; v_moved int := 0; v_remained int; v_link text;
  v_from_center text; v_to_center text;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('enrollments.cross_center', c.center_id);
  if c.type <> 'hifz' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_transfer_not_supported')); end if;
  if not c.active or c.archived_at is not null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_is_not_active')); end if;
  if p_to_center is null or p_to_center = c.center_id then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('to_center')));
  end if;
  perform private.require_perm('circles.manage', p_to_center, 'hifz');
  select name into v_to_center from public.centers where id = p_to_center and active;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active')); end if;
  select name into v_from_center from public.centers where id = c.center_id;

  -- المعلم: المختار، أو آخر معلم رئيسي للحلقة
  v_teacher := coalesce(p_teacher, (select t.user_id from public.circle_teachers t where t.circle_id = c.id and t.kind = 'main'
                                     order by t.valid_to is null desc, t.valid_to desc, t.valid_from desc limit 1));
  if v_teacher is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('teacher'))); end if;
  if not exists (select 1 from public.center_memberships m where m.user_id = v_teacher and m.center_id = p_to_center and m.role = 'teacher' and m.active) then
    -- معلم الحلقة الذي ما زال في المركز القديم يُفكّ من حلقاته ودوراته هناك وينتقل معها (قرار المالك، spec/90 §6-ج)
    if exists (select 1 from public.circle_teachers t where t.circle_id = c.id and t.user_id = v_teacher)
       and exists (select 1 from public.center_memberships m where m.user_id = v_teacher and m.center_id = c.center_id and m.role = 'teacher' and m.active) then
      perform private.transfer_staff(v_teacher, c.center_id, p_to_center);
      v_teacher_moved := true;
    else
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_not_in_target_center'));
    end if;
  end if;

  -- الحلقة الجديدة بخصائص القديمة (sub_code للدورات فقط، والمشرف اسم من المركز القديم فلا يُنسخ)
  begin
    insert into public.circles (center_id, name, type, gender, level, schedule, capacity, delivery_mode, meeting_link, location, age_group,
                                curriculum, schedule_note, program_id, start_date, group_link, plan_pages_per_day, plan_juz_target, plan_end_date,
                                programs, group_note, transferred_from)
    values (p_to_center, coalesce(nullif(btrim(p_name), ''), c.name), c.type, c.gender, c.level, c.schedule, c.capacity, c.delivery_mode,
            c.meeting_link, c.location, c.age_group, c.curriculum, c.schedule_note, c.program_id, c.start_date, c.group_link,
            c.plan_pages_per_day, c.plan_juz_target, c.plan_end_date, c.programs, c.group_note, c.id)
    returning * into n;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('reason', 'circle_name_taken'));
    when check_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name')));
  end;
  insert into public.circle_schedule_slots (circle_id, weekday, start_time, end_time)
  select n.id, s.weekday, s.start_time, s.end_time from public.circle_schedule_slots s where s.circle_id = c.id and s.valid_to is null;

  -- المعلمون: تنتهي إسنادات القديمة، ويُسند المعلم رئيسياً للجديدة
  update public.circle_teachers set valid_to = greatest(valid_from, current_date) where circle_id = c.id and valid_to is null;
  insert into public.circle_teachers (circle_id, user_id, kind, valid_from, created_by) values (n.id, v_teacher, 'main', current_date, v_me);

  -- الطلاب النشطون عدا المستثنين؛ وغير النشطين يبقون (لا يُسجَّل طالب غير نشط)
  for e in
    select x.id, x.student_id, x.start_date, x.program, x.course_program_id, s.home_center_id
      from public.enrollments x join public.students s on s.id = x.student_id
     where x.circle_id = c.id and x.status = 'active' and s.status = 'active' and not (x.student_id = any (coalesce(p_exclude, '{}')))
     order by x.start_date
  loop
    update public.enrollments set status = 'transferred', end_date = greatest(e.start_date, current_date) where id = e.id;
    if e.home_center_id = c.center_id then
      update public.students set home_center_id = p_to_center where id = e.student_id;
    end if;
    insert into public.enrollments (student_id, circle_id, center_id, start_date, program, course_program_id)
    values (e.student_id, n.id, p_to_center, current_date, e.program, e.course_program_id);
    v_moved := v_moved + 1;
  end loop;
  select count(*) into v_remained from public.enrollments where circle_id = c.id and status = 'active';

  -- طلبات نقل قائمة لم يعد لها موضع: لتسجيل انتهى بالنقل، أو إلى الحلقة القديمة وقد أُرشفت
  update public.transfer_requests r set status = 'void', decided_by = v_me, decided_at = now(), decision_note = 'نُقلت الحلقة إلى مركز آخر'
   where r.status in ('pending', 'pending_target')
     and ((r.from_circle_id = c.id and not exists (select 1 from public.enrollments x where x.id = r.from_enrollment_id and x.status = 'active'))
       or (r.to_circle_id = c.id and v_remained = 0));

  if v_remained = 0 then
    update public.circles set active = false, archived_at = now() where id = c.id;
  end if;

  -- الإشعارات: مشرفا المركزين والمعلم
  v_link := '/circles/' || n.id || '?tab=info';
  perform private.notify(m.user_id, 'circle_transfer', 'نُقلت حلقة إلى مركزك', n.name || ' من ' || v_from_center || ': ' || v_moved || ' طالباً', v_link, 'circle', n.id)
     from (select distinct user_id from public.center_memberships where center_id = p_to_center and active and role in ('center_supervisor', 'centers_amir') and user_id <> v_me) m;
  perform private.notify(m.user_id, 'circle_transfer', 'نُقلت حلقة من مركزك إلى ' || v_to_center,
           c.name || case when v_remained > 0 then ': بقي فيها ' || v_remained || ' طالباً بلا معلم' else ': أُرشفت' end,
           '/circles/' || c.id || '?tab=info', 'circle', c.id)
     from (select distinct user_id from public.center_memberships where center_id = c.center_id and active and role in ('center_supervisor', 'centers_amir') and user_id <> v_me) m;
  if v_teacher <> v_me then
    perform private.notify(v_teacher, 'circle_transfer', 'نُقلت حلقتك إلى ' || v_to_center, n.name, v_link, 'circle', n.id);
  end if;

  perform audit.log('circle.transfer_center', 'circle', n.id::text, p_to_center, null,
    jsonb_build_object('from_circle', c.id, 'from_center', c.center_id, 'teacher', v_teacher, 'teacher_moved', v_teacher_moved,
                       'moved', v_moved, 'excluded', coalesce(cardinality(p_exclude), 0), 'remained', v_remained));
  return jsonb_build_object('circle_id', n.id, 'moved', v_moved, 'remained', v_remained, 'archived', v_remained = 0, 'teacher_moved', v_teacher_moved);
end
$$;

-- ---------------------------------------------------------------- الواجهة العامة
create function public.circle_center_transfer_info(p_circle uuid, p_to_center uuid default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.circle_center_transfer_info(p_circle, p_to_center) $$;
create function public.transfer_circle_to_center(p_circle uuid, p_to_center uuid, p_teacher uuid default null, p_exclude uuid[] default null, p_name text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.transfer_circle_to_center(p_circle, p_to_center, p_teacher, p_exclude, p_name) $$;

revoke all on function private.circle_center_transfer_info(uuid, uuid), private.transfer_circle_to_center(uuid, uuid, uuid, uuid[], text),
  public.circle_center_transfer_info(uuid, uuid), public.transfer_circle_to_center(uuid, uuid, uuid, uuid[], text) from public, anon;
grant execute on function private.circle_center_transfer_info(uuid, uuid), private.transfer_circle_to_center(uuid, uuid, uuid, uuid[], text),
  public.circle_center_transfer_info(uuid, uuid), public.transfer_circle_to_center(uuid, uuid, uuid, uuid[], text) to authenticated;
