-- D136 (بطلب المالك 2026-11-20): «اسم مختصر» للبرنامج في الكتالوج يظهر في التقارير بدل الاسم الكامل
-- (مثلاً «دورة التلاوة والتجويد التأهيلية» ← «دورة تأهيلية»)؛ اختياري، وبلا قيمة يبقى الاسم الكامل.

alter table public.programs add column short_name text check (char_length(btrim(short_name)) between 2 and 40);

create function private.set_program_short_name(p_id uuid, p_short_name text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare g public.programs;
begin
  select * into g from public.programs where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('circles.manage', null, g.type) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  if nullif(btrim(p_short_name), '') is not null and char_length(btrim(p_short_name)) not between 2 and 40 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('short_name')));
  end if;
  update public.programs set short_name = nullif(btrim(p_short_name), '') where id = p_id returning * into g;
  return jsonb_build_object('id', g.id, 'short_name', g.short_name);
end
$$;

create function public.set_program_short_name(p_id uuid, p_short_name text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_program_short_name(p_id, p_short_name) $$;

revoke all on function private.set_program_short_name(uuid, text), public.set_program_short_name(uuid, text) from public, anon;
grant execute on function private.set_program_short_name(uuid, text), public.set_program_short_name(uuid, text) to authenticated;
