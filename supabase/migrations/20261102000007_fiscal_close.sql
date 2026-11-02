-- المرحلة 9-2 (spec/27، D94): إقفال شهري. الإقفال يشمل كل الأكاديمية (country_code = 'ALL') لأن الخزائن المركزية بلا بلد؛ وإعداد كل بلد يُضاف عند تعدد البلدان.

create function private.journal_period_open() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if exists (select 1 from public.fiscal_periods f where f.country_code = 'ALL' and f.status = 'closed'
              and f.year = extract(year from new.entry_date) and f.month = extract(month from new.entry_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'period_closed'));
  end if;
  return new;
end
$$;
create trigger trg_journal_period before insert on public.journal_entries for each row execute function private.journal_period_open();

create function private.set_period_status(p_year int, p_month int, p_closed boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_perm text := case when p_closed then 'finance.close_period' else 'finance.reopen_period' end;
begin
  if not private.has_permission(v_perm, null) then perform private.raise_error('forbidden', jsonb_build_object('permission', v_perm)); end if;
  if p_month is null or p_month not between 1 and 12 or p_year is null or p_year not between 2000 and 2100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  insert into public.fiscal_periods (country_code, year, month, status, closed_by, closed_at)
  values ('ALL', p_year, p_month, case when p_closed then 'closed' else 'open' end, (select auth.uid()), now())
  on conflict (country_code, year, month) do update set status = excluded.status, closed_by = excluded.closed_by, closed_at = excluded.closed_at;
  perform audit.log(case when p_closed then 'finance.close_period' else 'finance.reopen_period' end, 'fiscal_period', p_year || '-' || p_month, null);
  return jsonb_build_object('year', p_year, 'month', p_month, 'closed', p_closed);
end
$$;

create function private.list_closed_periods() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('year', f.year, 'month', f.month) order by f.year desc, f.month desc), '[]'::jsonb)
    from public.fiscal_periods f where f.country_code = 'ALL' and f.status = 'closed' and private.has_permission('finance.read', null)
$$;

revoke all on function private.journal_period_open() from public, anon, authenticated;
revoke all on function private.set_period_status(int, int, boolean), private.list_closed_periods() from public, anon;
grant execute on function private.set_period_status(int, int, boolean), private.list_closed_periods() to authenticated;
create function public.set_period_status(p_year int, p_month int, p_closed boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_period_status(p_year, p_month, p_closed) $$;
create function public.list_closed_periods() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_closed_periods() $$;
revoke all on function public.set_period_status(int, int, boolean), public.list_closed_periods() from public, anon;
grant execute on function public.set_period_status(int, int, boolean), public.list_closed_periods() to authenticated;
