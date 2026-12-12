-- Compute the three counters in one scan under the caller's row policies.
create function public.dashboard_exam_counts()
returns table(scoring bigint, scored bigint, scheduled bigint)
language sql stable security invoker set search_path = '' as $$
  select count(*) filter (where status='scoring'),
         count(*) filter (where status='scored'),
         count(*) filter (where status='scheduled')
  from public.exams where status in ('scoring','scored','scheduled');
$$;
revoke all on function public.dashboard_exam_counts() from public,anon;
grant execute on function public.dashboard_exam_counts() to authenticated;
notify pgrst, 'reload schema';
