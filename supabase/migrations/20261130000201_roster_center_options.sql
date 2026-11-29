-- The bounded roster already includes every student this caller can read.
-- Use their home centers plus direct center grants as an index filter.
create function private.small_roster_center_ids() returns uuid[]
language plpgsql stable security definer set search_path = '' as $$
declare
  students uuid[] := private.small_teacher_roster_ids();
begin
  if students is null then return null; end if;
  return array(select c.id from public.centers c
    where private.has_permission('centers.read', c.id)
       or c.id in (select s.home_center_id from public.students s where s.id = any(students)));
end $$;

create function public.roster_center_options() returns table(id uuid, name text)
language plpgsql stable security invoker set search_path = '' as $$
declare
  candidates uuid[] := private.small_roster_center_ids();
begin
  if candidates is null then
    return query select c.id, c.name::text from public.centers c order by c.name;
  else
    return query select c.id, c.name::text from public.centers c where c.id = any(candidates) order by c.name;
  end if;
end $$;
revoke all on function private.small_roster_center_ids(), public.roster_center_options() from public, anon;
grant execute on function private.small_roster_center_ids(), public.roster_center_options() to authenticated;
