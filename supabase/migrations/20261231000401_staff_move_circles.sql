-- D303 م-3 (spec/135 أ-1 وأ-2 وأ-5): حلقات المعلم عند نقله أو إزالته من المركز، وعند عودته إليه.
-- المغادرة: كل حلقة فيها طلاب ستبقى بلا معلم رئيسي يلزم لها اختيار صريح في p_circles: معلم بديل، أو null (تبقى بلا معلم).
-- العودة: حلقاته النشطة التي انتهى إسنادها بخروجه من المركز تُعرض، ويُسترجع منها ما يختاره المنفّذ (p_restore) إن كانت بلا معلم رئيسي.
-- نقل الحلقة مع معلمها (D221) يستدعي private.transfer_staff بثلاثة معاملات: يبقى كما كان بلا إلزام، وله معاينته.

-- ---------------------------------------------------------------- القوائم (داخلية، بلا فحص صلاحية)
-- vacates: تبقى بلا معلم رئيسي بخروجه. الدورة المنتهية وغير النشطة لا تحتاج معلماً.
create function private.staff_open_circles(p_user uuid, p_center uuid)
returns table (circle_id uuid, name text, group_note text, type text, kind text, students int, vacates boolean)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.name, c.group_note, c.type, t.kind, n.students,
         c.active and c.archived_at is null
           and not (c.type = 'course' and c.id in (select private.finished_course_ids()))
           and (t.kind = 'main' or not exists (select 1 from public.circle_teachers o where o.circle_id = c.id and o.kind = 'main' and o.valid_to is null))
    from public.circle_teachers t
    join public.circles c on c.id = t.circle_id
    cross join lateral (select count(*)::int as students from public.enrollments e where e.circle_id = c.id and e.status = 'active') n
   where t.user_id = p_user and t.valid_to is null and c.center_id = p_center
$$;

-- حلقة كان معلمها الرئيسي وانتهى إسناده لها يوم انتهت عضويته في المركز، وما زالت نشطة؛ main_teacher: معلمها الرئيسي الآن
create function private.staff_previous_circles(p_user uuid, p_center uuid)
returns table (circle_id uuid, name text, group_note text, type text, students int, ended_on date, main_teacher text)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.name, c.group_note, c.type,
         (select count(*)::int from public.enrollments e where e.circle_id = c.id and e.status = 'active'),
         l.valid_to,
         (select p.full_name from public.circle_teachers o join public.profiles p on p.id = o.user_id
           where o.circle_id = c.id and o.kind = 'main' and o.valid_to is null)
    from public.circles c
    join lateral (select t.valid_to, t.kind from public.circle_teachers t where t.circle_id = c.id and t.user_id = p_user
                   order by t.valid_to is null desc, t.valid_to desc, t.valid_from desc, t.created_at desc limit 1) l on true
   where c.center_id = p_center and c.active and c.archived_at is null
     and l.kind = 'main' and l.valid_to is not null
     and exists (select 1 from public.center_memberships m where m.user_id = p_user and m.center_id = p_center
                    and m.role = 'teacher' and not m.active and m.valid_to = l.valid_to)
     and not (c.type = 'course' and c.id in (select private.finished_course_ids()))
$$;

-- ---------------------------------------------------------------- المعاينة
create function private.staff_move_preview(p_user uuid, p_from_center uuid, p_to_center uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_out jsonb := jsonb_build_object('leaving', '[]'::jsonb, 'teachers', '[]'::jsonb, 'returning', '[]'::jsonb);
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_from_center is null and p_to_center is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('center')));
  end if;
  if p_from_center is not null then
    if not (private.has_permission('staff.transfer', p_from_center) or private.has_permission('staff.manage', p_from_center)) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage'));
    end if;
    v_out := v_out || jsonb_build_object(
      'leaving', coalesce((select jsonb_agg(jsonb_build_object('id', o.circle_id, 'name', o.name, 'group_note', o.group_note, 'type', o.type,
                    'kind', o.kind, 'students', o.students, 'vacates', o.vacates, 'needs_choice', o.vacates and o.students > 0,
                    'can_assign', private.has_permission('circles.manage', p_from_center, o.type),
                    'can_move', o.type = 'hifz' and o.vacates and private.has_permission('enrollments.cross_center', p_from_center))
                    order by (o.vacates and o.students > 0) desc, o.name, o.group_note)
                  from private.staff_open_circles(p_user, p_from_center) o), '[]'::jsonb),
      'teachers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name)
                  from public.center_memberships m join public.profiles p on p.id = m.user_id
                 where m.center_id = p_from_center and m.role = 'teacher' and m.active and p.active and p.id <> p_user), '[]'::jsonb));
  end if;
  if p_to_center is not null then
    if not (private.has_permission('staff.transfer', p_to_center) or private.has_permission('staff.manage', p_to_center)) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage'));
    end if;
    -- يدخل المركز معلماً: ليس معلماً فيه الآن، وإن كان نقلاً فهو معلم في مركزه الحالي
    if not exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_to_center and role = 'teacher' and active)
       and (p_from_center is null
            or exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_from_center and role = 'teacher' and active)) then
      v_out := v_out || jsonb_build_object('returning', coalesce((
        select jsonb_agg(jsonb_build_object('id', c.circle_id, 'name', c.name, 'group_note', c.group_note, 'type', c.type, 'students', c.students,
                 'ended_on', c.ended_on, 'main_teacher', c.main_teacher,
                 'can_restore', c.main_teacher is null and private.has_permission('circles.manage', p_to_center, c.type)) order by c.name, c.group_note)
          from private.staff_previous_circles(p_user, p_to_center) c), '[]'::jsonb));
    end if;
  end if;
  return v_out;
end
$$;

-- ---------------------------------------------------------------- المغادرة: إنهاء إسناداته وإسناد البدلاء
-- p_circles: [{circle_id, teacher_id|null}]. تعيد [{circle_id, teacher_id|null}] لكل حلقة انتهى إسنادها (للسجل).
create function private.staff_leave_circles(p_user uuid, p_center uuid, p_circles jsonb, p_strict boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_open jsonb; v_out jsonb; r record;
begin
  if p_circles is not null and (jsonb_typeof(p_circles) <> 'array' or jsonb_array_length(p_circles) > 200) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('circles')));
  end if;
  perform 1 from public.circles c where c.id in (select o.circle_id from private.staff_open_circles(p_user, p_center) o) order by c.id for update;
  select coalesce(jsonb_agg(to_jsonb(o)), '[]'::jsonb) into v_open from private.staff_open_circles(p_user, p_center) o;

  -- اختيار لحلقة لم تعد من حلقاته، أو مكرر، أو بديل لحلقة لها معلم رئيسي غيره: تغيّر ما عُرض على المنفّذ
  if exists (select 1 from jsonb_array_elements(coalesce(p_circles, '[]'::jsonb)) x
              where not exists (select 1 from jsonb_array_elements(v_open) o where o ->> 'circle_id' = x ->> 'circle_id'
                                   and (x ->> 'teacher_id' is null or (o ->> 'vacates')::boolean)))
     or (select count(*) <> count(distinct x ->> 'circle_id') from jsonb_array_elements(coalesce(p_circles, '[]'::jsonb)) x) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'staff_circles_changed'));
  end if;
  if p_strict and exists (select 1 from jsonb_array_elements(v_open) o
                           where (o ->> 'vacates')::boolean and (o ->> 'students')::int > 0
                             and not exists (select 1 from jsonb_array_elements(coalesce(p_circles, '[]'::jsonb)) x where x ->> 'circle_id' = o ->> 'circle_id')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'staff_circles_need_choice'));
  end if;

  update public.circle_teachers t set valid_to = greatest(t.valid_from, current_date)
   where t.user_id = p_user and t.valid_to is null
     and t.circle_id in (select (o ->> 'circle_id')::uuid from jsonb_array_elements(v_open) o);

  for r in select (x ->> 'circle_id')::uuid as circle_id, x ->> 'teacher_id' as teacher
             from jsonb_array_elements(coalesce(p_circles, '[]'::jsonb)) x where x ->> 'teacher_id' is not null loop
    if r.teacher = p_user::text or not exists (
         select 1 from public.center_memberships m join public.profiles p on p.id = m.user_id
          where m.user_id::text = r.teacher and m.center_id = p_center and m.role = 'teacher' and m.active and p.active) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'user_is_not_teacher_in_circle_center'));
    end if;
    -- صلاحية circles.manage بنوع الحلقة تُفحص فيها
    perform private.assign_circle_teacher(r.circle_id, r.teacher::uuid, 'main', current_date, null);
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object('circle_id', o ->> 'circle_id', 'teacher_id',
           (select x ->> 'teacher_id' from jsonb_array_elements(coalesce(p_circles, '[]'::jsonb)) x where x ->> 'circle_id' = o ->> 'circle_id'))), '[]'::jsonb)
    into v_out from jsonb_array_elements(v_open) o;
  return v_out;
end
$$;

-- ---------------------------------------------------------------- العودة: من تاريخ اليوم، ولا يُستبدل معلم قائم
create function private.staff_restore_circles(p_user uuid, p_center uuid, p_restore uuid[]) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_circle uuid; v_main text;
begin
  for v_circle in select distinct x from unnest(coalesce(p_restore, '{}')) x order by x loop
    perform 1 from public.circles where id = v_circle for update;
    select c.main_teacher into v_main from private.staff_previous_circles(p_user, p_center) c where c.circle_id = v_circle;
    if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'staff_circles_changed')); end if;
    if v_main is not null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_main_teacher')); end if;
    perform private.assign_circle_teacher(v_circle, p_user, 'main', current_date, null);
  end loop;
end
$$;

-- ---------------------------------------------------------------- النقل
create function private.move_staff(p_user uuid, p_from_center uuid, p_to_center uuid, p_circles jsonb, p_restore uuid[], p_strict boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_roles text[];
  r text;
  v_ended jsonb;
begin
  if p_from_center = p_to_center then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('to_center'))); end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then perform private.raise_error('not_found'); end if;
  perform private.require_perm('staff.transfer', p_from_center);
  perform private.require_perm('staff.transfer', p_to_center);
  if not exists (select 1 from public.centers where id = p_to_center and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
  end if;
  if exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_from_center and role = 'center_supervisor' and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'supervisor_must_be_replaced_first'));
  end if;
  select array_agg(distinct role) into v_roles from public.center_memberships
  where user_id = p_user and center_id = p_from_center and active and role in ('teacher', 'staff');
  if v_roles is null then perform private.raise_error('not_found'); end if;

  v_ended := private.staff_leave_circles(p_user, p_from_center, p_circles, p_strict);
  update public.center_memberships set active = false, valid_to = greatest(valid_from, current_date)
  where user_id = p_user and center_id = p_from_center and active and role = any (v_roles);
  foreach r in array v_roles loop
    if not exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_to_center and role = r and active) then
      insert into public.center_memberships (user_id, center_id, role, valid_from) values (p_user, p_to_center, r, current_date);
    end if;
  end loop;
  perform private.staff_restore_circles(p_user, p_to_center, p_restore);
  perform audit.log('staff_transferred', 'center_memberships', p_user::text, p_from_center, null,
    jsonb_build_object('user', p_user, 'to_center', p_to_center, 'circles', v_ended, 'restored', to_jsonb(coalesce(p_restore, '{}'))));
  return jsonb_build_object('user_id', p_user, 'from_center', p_from_center, 'to_center', p_to_center, 'roles', to_jsonb(v_roles));
end
$$;

-- لنقل الحلقة مع معلمها (private.transfer_circle_to_center) وحده
create or replace function private.transfer_staff(p_user uuid, p_from_center uuid, p_to_center uuid) returns jsonb
language sql security definer set search_path = ''
as $$ select private.move_staff(p_user, p_from_center, p_to_center, null, null, false) $$;
revoke all on function private.transfer_staff(uuid, uuid, uuid) from public, anon, authenticated;

create function private.transfer_staff_checked(p_user uuid, p_from_center uuid, p_to_center uuid, p_circles jsonb, p_restore uuid[]) returns jsonb
language sql security definer set search_path = ''
as $$ select private.move_staff(p_user, p_from_center, p_to_center, p_circles, p_restore, true) $$;

drop function public.transfer_staff(uuid, uuid, uuid);
create function public.transfer_staff(p_user uuid, p_from_center uuid, p_to_center uuid, p_circles jsonb default null, p_restore uuid[] default null) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.transfer_staff_checked(p_user, p_from_center, p_to_center, p_circles, p_restore) $$;

-- ---------------------------------------------------------------- الإزالة من المركز
drop function public.remove_staff_from_center(uuid, uuid);
drop function private.remove_staff_from_center(uuid, uuid);
create function private.remove_staff_from_center(p_user uuid, p_center uuid, p_circles jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_ended jsonb;
begin
  if p_user = (select auth.uid()) then perform private.raise_error('forbidden'); end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then perform private.raise_error('not_found'); end if;
  perform private.require_perm('staff.manage', p_center);
  if exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_center and role = 'center_supervisor' and active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'supervisor_must_be_replaced_first'));
  end if;
  if not exists (select 1 from public.center_memberships where user_id = p_user and center_id = p_center and active and role in ('teacher', 'staff')) then
    perform private.raise_error('not_found');
  end if;
  v_ended := private.staff_leave_circles(p_user, p_center, p_circles, true);
  update public.center_memberships set active = false, valid_to = greatest(valid_from, current_date)
  where user_id = p_user and center_id = p_center and active and role in ('teacher', 'staff');
  perform audit.log('staff_removed_from_center', 'center_memberships', p_user::text, p_center, null, jsonb_build_object('user', p_user, 'circles', v_ended));
  return jsonb_build_object('user_id', p_user, 'center_id', p_center);
end
$$;
create function public.remove_staff_from_center(p_user uuid, p_center uuid, p_circles jsonb default null) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.remove_staff_from_center(p_user, p_center, p_circles) $$;

-- ---------------------------------------------------------------- الإضافة إلى مركز مع استرجاع حلقاته السابقة فيه
create function private.add_staff_to_center(p_user uuid, p_center uuid, p_role text, p_restore uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_out jsonb;
begin
  if p_role is null or p_role not in ('teacher', 'staff') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('role')));
  end if;
  v_out := private.set_center_membership(p_user, p_center, p_role, true, null, null);
  if p_role = 'teacher' and cardinality(p_restore) > 0 then
    perform private.staff_restore_circles(p_user, p_center, p_restore);
    perform audit.log('staff_circles_restored', 'center_memberships', p_user::text, p_center, null, jsonb_build_object('user', p_user, 'restored', to_jsonb(p_restore)));
  end if;
  return v_out;
end
$$;
create function public.add_staff_to_center(p_user uuid, p_center uuid, p_role text, p_restore uuid[] default null) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.add_staff_to_center(p_user, p_center, p_role, p_restore) $$;
create function public.staff_move_preview(p_user uuid, p_from_center uuid default null, p_to_center uuid default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.staff_move_preview(p_user, p_from_center, p_to_center) $$;

revoke all on function
  private.staff_open_circles(uuid, uuid), private.staff_previous_circles(uuid, uuid), private.staff_leave_circles(uuid, uuid, jsonb, boolean),
  private.staff_restore_circles(uuid, uuid, uuid[]), private.move_staff(uuid, uuid, uuid, jsonb, uuid[], boolean),
  private.staff_move_preview(uuid, uuid, uuid), private.transfer_staff_checked(uuid, uuid, uuid, jsonb, uuid[]),
  private.remove_staff_from_center(uuid, uuid, jsonb), private.add_staff_to_center(uuid, uuid, text, uuid[]),
  public.staff_move_preview(uuid, uuid, uuid), public.transfer_staff(uuid, uuid, uuid, jsonb, uuid[]),
  public.remove_staff_from_center(uuid, uuid, jsonb), public.add_staff_to_center(uuid, uuid, text, uuid[])
  from public, anon, authenticated;
grant execute on function
  private.staff_move_preview(uuid, uuid, uuid), private.transfer_staff_checked(uuid, uuid, uuid, jsonb, uuid[]),
  private.remove_staff_from_center(uuid, uuid, jsonb), private.add_staff_to_center(uuid, uuid, text, uuid[]),
  public.staff_move_preview(uuid, uuid, uuid), public.transfer_staff(uuid, uuid, uuid, jsonb, uuid[]),
  public.remove_staff_from_center(uuid, uuid, jsonb), public.add_staff_to_center(uuid, uuid, text, uuid[])
  to authenticated;
notify pgrst, 'reload schema';
