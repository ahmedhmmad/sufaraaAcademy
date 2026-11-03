-- 10-3 (spec/31، D97، بنود 9-م): تقرير المتبرعين وكشف حساب أو خزينة، لكل عملة على حدة (D7).

-- المتبرعون لفترة: لكل متبرع (والمجهول مجمَّع) وعملة: العدد، والنقدي، والقيمة التقديرية للعيني، والأغراض
create function private.donors_report(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission('donations.read', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'donations.read'));
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('donor', q.donor, 'currency', q.currency, 'count', q.n, 'cash', q.cash, 'in_kind', q.in_kind,
                                                       'purposes', q.purposes, 'last_date', q.last_date) order by q.currency, q.cash desc nulls last, q.donor)
    from (select case when d.anonymous then 'متبرع مجهول' else btrim(d.donor_name) end as donor, d.currency, count(*) as n,
                 coalesce(sum(d.amount) filter (where d.kind = 'cash'), 0) as cash,
                 coalesce(sum(d.estimated_value) filter (where d.kind = 'in_kind'), 0) as in_kind,
                 string_agg(distinct nullif(btrim(d.purpose), ''), '، ') as purposes, max(d.donation_date) as last_date
            from public.donations d
           where d.donation_date between p_from and p_to
           group by 1, 2) q), '[]'::jsonb);
end
$$;

-- كشف حساب: الرصيد الافتتاحي قبل الفترة، ثم كل سطر بقيده ورصيد جارٍ (مدين − دائن)
create function private.account_statement(p_account uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  a public.accounts;
  v_open numeric;
begin
  if not (private.has_permission('finance.read', null) and exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.read'));
  end if;
  select * into a from public.accounts where id = p_account;
  if not found then perform private.raise_error('not_found'); end if;
  select coalesce(sum(l.debit - l.credit), 0) into v_open
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.account_id = a.id and e.entry_date < p_from;
  return jsonb_build_object('account', jsonb_build_object('code', a.code, 'name', a.name, 'type', a.type, 'currency', a.currency),
    'from', p_from, 'to', p_to, 'opening', v_open,
    'lines', coalesce((select jsonb_agg(jsonb_build_object('date', x.entry_date, 'number', x.number, 'description', x.description,
                                                            'debit', x.debit, 'credit', x.credit, 'balance', x.balance) order by x.entry_date, x.number, x.id)
      from (select e.entry_date, e.number, e.description, l.id, l.debit, l.credit,
                   v_open + sum(l.debit - l.credit) over (order by e.entry_date, e.number, l.id) as balance
              from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
             where l.account_id = a.id and e.entry_date between p_from and p_to) x), '[]'::jsonb));
end
$$;

revoke all on function private.donors_report(date, date), private.account_statement(uuid, date, date) from public, anon;
grant execute on function private.donors_report(date, date), private.account_statement(uuid, date, date) to authenticated;
create function public.donors_report(p_from date, p_to date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.donors_report(p_from, p_to) $$;
create function public.account_statement(p_account uuid, p_from date, p_to date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.account_statement(p_account, p_from, p_to) $$;
revoke all on function public.donors_report(date, date), public.account_statement(uuid, date, date) from public, anon;
grant execute on function public.donors_report(date, date), public.account_statement(uuid, date, date) to authenticated;
