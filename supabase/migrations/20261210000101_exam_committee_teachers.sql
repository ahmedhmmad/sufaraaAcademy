-- spec/107 المهمة 6: المعلم لا يقرأ عضويات المركز (staff.read)، فيحتاج التطبيق قائمة معلمي مركز الحلقة
-- لاختيار لجنة الاختبار. تُعاد للمخوَّل بإنشاء اختبار في الحلقة وحده (صلاحية exams.create أو معلم الحلقة).
create function private.exam_committee_teachers(p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('exams.create', c.center_id, 'hifz')
          or (private.actor_ok(v_actor) and private.teaches_circle_for(v_actor, p_circle))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'exams.create'));
  end if;
  return jsonb_build_object(
    'center_id', c.center_id,
    'teachers', (select coalesce(jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', x.full_name) order by x.full_name), '[]')
                   from (select distinct m.user_id, p.full_name
                           from public.center_memberships m join public.profiles p on p.id = m.user_id
                          where m.center_id = c.center_id and m.active and m.role = 'teacher' and private.actor_ok(m.user_id)) x));
end
$$;

create function public.exam_committee_teachers(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.exam_committee_teachers(p_circle) $$;

revoke all on function private.exam_committee_teachers(uuid), public.exam_committee_teachers(uuid) from public, anon;
grant execute on function private.exam_committee_teachers(uuid), public.exam_committee_teachers(uuid) to authenticated;
