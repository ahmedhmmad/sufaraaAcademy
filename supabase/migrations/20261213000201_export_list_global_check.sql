create or replace function private.list_exportable_circles() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center', ce.name,
           'teacher', (select p.full_name from public.circle_teachers ct join public.profiles p on p.id = ct.user_id
                       where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from desc limit 1))
         order by ce.name, c.type, c.name), '[]'::jsonb)
  from public.circles c
  join public.centers ce on ce.id = c.center_id
  where c.active and case
    when (select private.has_permission('reports.export', null)) then true
    else private.has_circle_perm('reports.export', c.id)
  end
$$;
