-- المرحلة 9-8 (spec/27): ميزان المراجعة وكشف الإيرادات والمصروفات لفترة، لكل عملة على حدة (D7).
create function private.finance_report(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (private.has_permission('finance.read', null) and exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.read'));
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', q.code, 'name', q.name, 'type', q.type, 'currency', q.currency, 'debit', q.debit, 'credit', q.credit) order by q.currency, q.code)
    from (select a.code, a.name, a.type, a.currency, sum(l.debit) debit, sum(l.credit) credit
            from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.id = l.account_id
           where e.entry_date between p_from and p_to group by a.id) q), '[]'::jsonb);
end
$$;
revoke all on function private.finance_report(date, date) from public, anon;
grant execute on function private.finance_report(date, date) to authenticated;
create function public.finance_report(p_from date, p_to date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.finance_report(p_from, p_to) $$;
revoke all on function public.finance_report(date, date) from public, anon;
grant execute on function public.finance_report(date, date) to authenticated;
