-- spec/99 المرحلة د (بطلب المالك 2026-12-01): تغيير برنامج عدة طلاب في حلقة تحفيظ دفعة واحدة.
-- كل تسجيل يمر بـ set_enrollment_program نفسها (الصلاحية enrollments.manage، وبرامج الحلقة، وسجل فترات البرنامج spec/98
-- وتدقيقه)، في معاملة واحدة: إن رُفض واحد لم يتغير أحد. ومن برنامجه هو المختار يُتخطّى.

create function private.set_enrollments_program(p_circle uuid, p_enrollments uuid[], p_program text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_id uuid;
  v_cur text;
  v_ver int;
  n int := 0;
  v_skip int := 0;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('enrollments.manage', c.center_id, c.type);
  if coalesce(cardinality(p_enrollments), 0) = 0 or cardinality(p_enrollments) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('enrollments')));
  end if;
  if exists (select 1 from unnest(p_enrollments) x(id)
              where not exists (select 1 from public.enrollments e where e.id = x.id and e.circle_id = p_circle)) then
    perform private.raise_error('not_found');
  end if;
  foreach v_id in array (select array_agg(distinct x) from unnest(p_enrollments) x) loop
    select e.program, e.version into v_cur, v_ver from public.enrollments e where e.id = v_id;
    if v_cur is not distinct from p_program then
      v_skip := v_skip + 1;
      continue;
    end if;
    perform private.set_enrollment_program(v_id, p_program, v_ver, null);
    n := n + 1;
  end loop;
  perform audit.log('enrollments_program_bulk', 'circles', c.id::text, c.center_id, array['program'],
    jsonb_build_object('program', p_program, 'changed', n, 'skipped', v_skip, 'enrollments', to_jsonb(p_enrollments)));
  return jsonb_build_object('changed', n, 'skipped', v_skip);
end
$$;

create function public.set_enrollments_program(p_circle uuid, p_enrollments uuid[], p_program text)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_enrollments_program(p_circle, p_enrollments, p_program) $$;

revoke all on function private.set_enrollments_program(uuid, uuid[], text), public.set_enrollments_program(uuid, uuid[], text) from public, anon;
grant execute on function private.set_enrollments_program(uuid, uuid[], text), public.set_enrollments_program(uuid, uuid[], text) to authenticated;
