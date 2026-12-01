-- spec/99 المرحلة ب (بطلب المالك 2026-12-01): برنامج افتراضي لحلقة التحفيظ. كل طالب يُسجَّل فيها بلا برنامج محدد
-- (المزامنة، والاستيراد، وتطبيق المعلم القديم) يأخذه، ونماذج الويب تختاره مسبقاً. يُضبط بصلاحية إدارة الحلقات نفسها.

alter table public.circles add column default_program text references public.hifz_programs (code);

create or replace function private.enrollments_program_check() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  select * into c from public.circles where id = new.circle_id;
  if c.type = 'course' then
    new.program := (select h.code from public.hifz_programs h where h.course_program_id = coalesce(new.course_program_id, c.program_id));
    return new;
  end if;
  if new.program is null then
    new.program := case when c.default_program = any (c.programs) then c.default_program
                        when 'hifz' = any (c.programs) then 'hifz' else c.programs[1] end;
  end if;
  if new.program is null or not (new.program = any (c.programs)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
  end if;
  return new;
end
$$;

create function private.set_circle_default_program(p_circle uuid, p_program text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_old text;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if c.type <> 'hifz' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_hifz')); end if;
  p_program := nullif(btrim(p_program), '');
  if p_program is not null and not (p_program = any (c.programs)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
  end if;
  v_old := c.default_program;
  update public.circles set default_program = p_program where id = p_circle;
  perform audit.log('circle_default_program_set', 'circles', c.id::text, c.center_id, array['default_program'],
                    jsonb_build_object('from', v_old, 'to', p_program));
  return jsonb_build_object('circle_id', c.id, 'default_program', p_program);
end
$$;

create function public.set_circle_default_program(p_circle uuid, p_program text)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_circle_default_program(p_circle, p_program) $$;

revoke all on function private.set_circle_default_program(uuid, text), public.set_circle_default_program(uuid, text) from public, anon;
grant execute on function private.set_circle_default_program(uuid, text), public.set_circle_default_program(uuid, text) to authenticated;
revoke all on function private.enrollments_program_check() from public, anon, authenticated;
