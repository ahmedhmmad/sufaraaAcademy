-- D104: لوحة الأوائل (الأكثر اجتهاداً، تسميعاً، حفظاً...). معيار الاجتهاد قيم وأوزان تضعها الإدارة (settings.manage) لا معيار ثابت.

create table public.ranking_config (
  id smallint primary key default 1 check (id = 1),
  weights jsonb not null default '{"new_pages": 1, "review_pages": 0.5, "reading_pages": 1, "tathbeet_pages": 0.5, "attendance_days": 2, "work_days": 1}'::jsonb,
  updated_by uuid,
  updated_at timestamptz not null default now()
);
insert into public.ranking_config (id) values (1);
alter table public.ranking_config enable row level security;
alter table public.ranking_config force row level security;
create policy ranking_config_select on public.ranking_config for select to authenticated using (private.current_user_active());
revoke all on public.ranking_config from public, anon, authenticated;
grant select on public.ranking_config to authenticated;

create function private.set_ranking_weights(p_weights jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  k text;
begin
  perform private.require_perm('settings.manage', null);
  if p_weights is null or jsonb_typeof(p_weights) <> 'object' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('weights')));
  end if;
  for k in select jsonb_object_keys(p_weights) loop
    if k not in ('new_pages', 'review_pages', 'reading_pages', 'tathbeet_pages', 'attendance_days', 'work_days')
       or jsonb_typeof(p_weights -> k) <> 'number' or (p_weights ->> k)::numeric < 0 or (p_weights ->> k)::numeric > 1000 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('weights')));
    end if;
  end loop;
  update public.ranking_config set weights = weights || p_weights, updated_by = (select auth.uid()), updated_at = now() where id = 1;
  return (select weights from public.ranking_config where id = 1);
end
$$;
create function public.set_ranking_weights(p_weights jsonb) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.set_ranking_weights(p_weights) $$;

create function private.get_leaderboard(p_from date, p_to date, p_center uuid, p_program text, p_limit int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_from date := coalesce(p_from, date_trunc('month', current_date)::date);
  v_to date := coalesce(p_to, current_date);
  v_w jsonb;
  v_rows jsonb;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if v_to < v_from or v_to - v_from > 366 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  if p_program is not null and p_program not in ('hifz', 'arabic_reading', 'tathbeet') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
  end if;
  select weights into v_w from public.ranking_config where id = 1;

  select coalesce(jsonb_agg(x order by (x ->> 'score')::numeric desc, x ->> 'name'), '[]'::jsonb) into v_rows from (
    select jsonb_build_object(
      'student_id', s.id, 'name', p.full_name, 'center', ce.name, 'program', m.program,
      'new_pages', m.new_p, 'review_pages', m.rev_p, 'reading_pages', m.read_p, 'tathbeet_pages', m.tath_p,
      'work_days', m.wdays, 'sessions', m.sessions, 'attendance_days', coalesce(a.days, 0),
      'score', round(
          m.new_p * coalesce((v_w ->> 'new_pages')::numeric, 0) + m.rev_p * coalesce((v_w ->> 'review_pages')::numeric, 0)
        + m.read_p * coalesce((v_w ->> 'reading_pages')::numeric, 0) + m.tath_p * coalesce((v_w ->> 'tathbeet_pages')::numeric, 0)
        + m.wdays * coalesce((v_w ->> 'work_days')::numeric, 0) + coalesce(a.days, 0) * coalesce((v_w ->> 'attendance_days')::numeric, 0), 2)) as x
    from public.students s
    join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = s.home_center_id
    cross join lateral (
      select coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0) / 4 as new_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'review'), 0) / 4 as rev_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'reading'), 0) / 4 as read_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'tathbeet'), 0) / 4 as tath_p,
             count(distinct w.work_date) as wdays,
             count(*) filter (where w.kind <> 'new_assignment') as sessions,
             (select e.program from public.enrollments e where e.student_id = s.id and e.status = 'active' order by e.start_date desc limit 1) as program
      from public.student_work w
      where w.student_id = s.id and w.voided_at is null and w.kind <> 'new_assignment' and w.work_date between v_from and v_to) m
    left join lateral (select count(*) as days from public.student_attendance sa
                        where sa.student_id = s.id and sa.status in ('present', 'late') and sa.work_date between v_from and v_to) a on true
    where s.status = 'active' and (p_center is null or s.home_center_id = p_center)
      and private.has_permission('stats.read', s.home_center_id)
      and (p_program is null or m.program = p_program)
      and (m.sessions > 0 or coalesce(a.days, 0) > 0)
    order by (m.new_p * coalesce((v_w ->> 'new_pages')::numeric, 0) + m.rev_p * coalesce((v_w ->> 'review_pages')::numeric, 0)
            + m.read_p * coalesce((v_w ->> 'reading_pages')::numeric, 0) + m.tath_p * coalesce((v_w ->> 'tathbeet_pages')::numeric, 0)
            + m.wdays * coalesce((v_w ->> 'work_days')::numeric, 0) + coalesce(a.days, 0) * coalesce((v_w ->> 'attendance_days')::numeric, 0)) desc
    limit greatest(1, least(coalesce(p_limit, 200), 1000))) t;

  return jsonb_build_object('from', v_from, 'to', v_to, 'weights', v_w, 'rows', v_rows);
end
$$;
create function public.get_leaderboard(p_from date default null, p_to date default null, p_center uuid default null, p_program text default null, p_limit int default 200)
returns jsonb language sql stable security invoker set search_path = ''
as $$ select private.get_leaderboard(p_from, p_to, p_center, p_program, p_limit) $$;

revoke all on function private.set_ranking_weights(jsonb), private.get_leaderboard(date, date, uuid, text, int),
  public.set_ranking_weights(jsonb), public.get_leaderboard(date, date, uuid, text, int) from public, anon;
grant execute on function private.set_ranking_weights(jsonb), private.get_leaderboard(date, date, uuid, text, int),
  public.set_ranking_weights(jsonb), public.get_leaderboard(date, date, uuid, text, int) to authenticated;
