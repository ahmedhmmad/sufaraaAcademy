-- Only the current user's bounded, already permission-checked teaching roster.
-- An active user with students.read for a student can read that student's profile
-- (private.can_see_profile). Center names remain subject to normal center RLS.
create function private.bounded_roster_records()
returns table(id uuid, status text, home_center_id uuid, pending_identity boolean, full_name text, username text)
language sql stable security definer set search_path = '' as $$
  select s.id, s.status::text, s.home_center_id, s.pending_identity, p.full_name, p.username::text
  from unnest(private.small_teacher_roster_ids()) allowed(student_id)
  join public.students s on s.id = allowed.student_id
  join public.profiles p on p.id = s.profile_id
  where (select private.current_user_active())
  order by s.created_at desc
$$;

create function public.bounded_roster_records()
returns table(id uuid, status text, home_center_id uuid, pending_identity boolean, full_name text, username text)
language sql stable security invoker set search_path = '' as $$
  select * from private.bounded_roster_records()
$$;
revoke all on function private.bounded_roster_records(), public.bounded_roster_records() from public, anon;
grant execute on function private.bounded_roster_records(), public.bounded_roster_records() to authenticated;
