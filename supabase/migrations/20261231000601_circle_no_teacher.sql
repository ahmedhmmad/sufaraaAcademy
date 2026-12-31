-- D303 م-4 (spec/135 أ-3 وأ-4): حلقة فيها طلاب فقدت معلمها الرئيسي تُشعِر مشرف المركز، والمعلم يطلب إعادة حلقته السابقة.
-- الإشعار مشغّل على الإسنادات نفسها فيشمل كل طريق (نقل، إزالة، إنهاء إسناد، حذف حساب)، ومؤجل إلى نهاية المعاملة
-- كي لا يُشعِر بتبديل المعلم أو بأرشفة الحلقة في العملية نفسها.

-- نشطة، وليست دورة منتهية، وفيها طلاب، وبلا معلم رئيسي؛ تعيد عدد طلابها، وإلا null
create function private.vacant_circle_students(p_circle uuid) returns int
language sql stable security definer set search_path = ''
as $$
  select n.students from public.circles c
   cross join lateral (select count(*)::int as students from public.enrollments e where e.circle_id = c.id and e.status = 'active') n
   where c.id = p_circle and c.active and c.archived_at is null and n.students > 0
     and not exists (select 1 from public.circle_teachers t where t.circle_id = c.id and t.kind = 'main' and t.valid_to is null)
     and not (c.type = 'course' and c.id in (select private.finished_course_ids()))
$$;

-- مشرف مركز الحلقة؛ وإن لم يكن للمركز مشرف نشط فمن يدير حلقاته
create function private.notify_circle_supervisor(p_circle uuid, p_kind text, p_title text, p_body text) returns void
language plpgsql security definer set search_path = ''
as $$
declare c public.circles; v_link text := '/circles/' || p_circle; v_to uuid[];
begin
  select * into c from public.circles where id = p_circle;
  select array_agg(distinct m.user_id) into v_to
    from public.center_memberships m join public.profiles p on p.id = m.user_id
   where m.center_id = c.center_id and m.role = 'center_supervisor' and m.active and p.active;
  if v_to is null then
    perform private.notify_permitted('circles.manage', c.center_id, c.type, p_kind, p_title, p_body, v_link, 'circle', p_circle);
    return;
  end if;
  -- مرة واحدة في العملية؛ ونقل الحلقة (D221) يُبلغه بما بقي فيها بلا معلم
  perform private.notify(u, p_kind, p_title, p_body, v_link, 'circle', p_circle) from unnest(v_to) u
   where not exists (select 1 from public.notifications n where n.user_id = u and n.created_at = now()
                        and n.entity_id = p_circle and n.kind in (p_kind, 'circle_transfer'));
end
$$;

create function private.circle_lost_teacher() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_students int := private.vacant_circle_students(old.circle_id);
begin
  if v_students is not null then
    perform private.notify_circle_supervisor(old.circle_id, 'circle_no_teacher',
              case c.type when 'course' then 'دورة بلا معلم' else 'حلقة بلا معلم' end, c.name || ' · الطلاب: ' || v_students)
       from public.circles c where c.id = old.circle_id;
  end if;
  return null;
end
$$;
create constraint trigger trg_circle_lost_teacher after update or delete on public.circle_teachers
  deferrable initially deferred for each row when (old.kind = 'main' and old.valid_to is null)
  execute function private.circle_lost_teacher();

-- ---------------------------------------------------------------- أ-4: قبل فتح حلقة جديدة
-- حلقات التحفيظ التي كان المستخدم معلمها الرئيسي في مراكزه الحالية، وفيها طلاب، وبلا معلم رئيسي الآن.
-- requested: طلب إعادتها منذ انتهاء إسناده
create function private.teacher_vacant_circles() returns table (id uuid, name text, group_note text, center_id uuid, students int, ended_on date, requested boolean)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.name, c.group_note, c.center_id, v.students, l.ended_on,
         exists (select 1 from audit.audit_log a where a.entity_type = 'circle' and a.entity_id = c.id::text
                    and a.action = 'circle_return_requested' and a.actor_id = (select auth.uid()) and a.at::date >= l.ended_on)
    from (select t.circle_id, max(t.valid_to) as ended_on from public.circle_teachers t
           where t.user_id = (select auth.uid()) and t.kind = 'main' and t.valid_to is not null group by t.circle_id) l
    join public.circles c on c.id = l.circle_id and c.type = 'hifz'
    cross join lateral (select private.vacant_circle_students(c.id) as students) v
   where v.students is not null and private.current_user_active()
     and exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.center_id = c.center_id and m.role = 'teacher' and m.active)
$$;
create function public.teacher_vacant_circles() returns jsonb
language sql stable security invoker set search_path = ''
as $$ select coalesce(jsonb_agg(to_jsonb(v) order by v.ended_on desc, v.name), '[]'::jsonb) from private.teacher_vacant_circles() v $$;

-- يُشعِر المشرف ولا يُسند؛ وتكرار الطلب لا يكرر الإشعار
create function private.request_circle_return(p_circle uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles; v record; v_name text;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.center_id = c.center_id and m.role = 'teacher' and m.active) then
    perform private.raise_error('forbidden');
  end if;
  select * into v from private.teacher_vacant_circles() x where x.id = p_circle;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_vacant')); end if;
  if not v.requested then
    select full_name into v_name from public.profiles where id = (select auth.uid());
    perform private.notify_circle_supervisor(p_circle, 'circle_return_request', 'معلم يطلب إعادة حلقته', v_name || ' · ' || c.name);
    perform audit.log('circle_return_requested', 'circle', p_circle::text, c.center_id);
  end if;
  return jsonb_build_object('circle_id', p_circle);
end
$$;
create function public.request_circle_return(p_circle uuid) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.request_circle_return(p_circle) $$;

revoke all on function private.vacant_circle_students(uuid), private.notify_circle_supervisor(uuid, text, text, text), private.circle_lost_teacher(),
  private.teacher_vacant_circles(), private.request_circle_return(uuid), public.teacher_vacant_circles(), public.request_circle_return(uuid)
  from public, anon, authenticated;
grant execute on function private.teacher_vacant_circles(), private.request_circle_return(uuid),
  public.teacher_vacant_circles(), public.request_circle_return(uuid) to authenticated;
notify pgrst, 'reload schema';
