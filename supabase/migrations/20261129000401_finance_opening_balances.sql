-- Opening lots use the same reservations, FX snapshots and payout allocator as receipts.
alter table public.finance_receipts
  drop constraint finance_receipts_method_check,
  add constraint finance_receipts_method_check check (method in ('cash','bank','card','electronic','other','opening')),
  add column opening_mode text,
  add column opening_reference text,
  add constraint finance_receipts_opening_details_check check (
    (method <> 'opening' and opening_mode is null and opening_reference is null)
    or (method = 'opening' and opening_mode is not null and opening_mode in ('existing','equity')
      and opening_reference is not null and length(btrim(opening_reference)) between 3 and 500)
  );

create unique index finance_receipts_opening_account on public.finance_receipts(center_id,account_id)
  where method = 'opening';

create or replace function private.finance_reverse_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.journal_entries where id = new.reverses_id
    and source_type in ('finance_receipt','finance_voucher','finance_payroll','finance_opening')) then
    perform private.raise_error('invalid_state', '{"reason":"finance_linked_entry"}');
  end if;
  return new;
end
$$;

create function private.record_finance_opening(p_center uuid,p_account uuid,p_currency text,p_amount numeric,
  p_on date,p_mode text,p_reference text,p_operation uuid,p_quote uuid,p_rates jsonb,p_source text,p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_actor uuid := auth.uid();
declare v_today date;
declare a public.accounts;
declare v public.finance_receipts;
declare e public.journal_entries;
declare v_equity uuid;
declare v_booked numeric;
declare v_reconciled numeric;
declare v_reserved numeric;
declare v_reserved_on numeric;
declare v_reference text := btrim(p_reference);
begin
  if p_center is null or not private.has_permission('finance.post_entry',p_center) then
    perform private.raise_error('forbidden');
  end if;
  select private.finance_center_date(c.id) into v_today from public.centers c where c.id = p_center and c.active;
  if v_today is null or p_on is null or not isfinite(p_on) or p_on > v_today or p_operation is null
    or not private.finance_supported(p_currency)
    or p_amount is null or not (p_amount between 0.01 and 999999999999.99) or p_amount <> round(p_amount,2)
    or p_mode is null or p_mode not in ('existing','equity')
    or v_reference is null or length(v_reference) not between 3 and 500 then
    perform private.raise_error('validation_failed','{"fields":["date","amount","currency","reference"]}');
  end if;

  -- Match the lock order used by receipt entry and voucher spending.
  perform pg_advisory_xact_lock(hashtextextended('finance-receipt:' || v_actor || ':' || p_operation,0));
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || p_center,0));
  select * into v from public.finance_receipts where entered_by = v_actor and operation = p_operation;
  if found then
    if v.method <> 'opening' or v.center_id <> p_center or v.account_id is distinct from p_account
      or v.currency <> p_currency or v.amount <> p_amount or v.received_on <> p_on
      or v.opening_mode <> p_mode or v.opening_reference <> v_reference then
      perform private.raise_error('idempotency_key_reused');
    end if;
    return to_jsonb(v);
  end if;

  select * into a from public.accounts
    where id = p_account and active and type = 'asset' and currency = p_currency
      and subtype in ('treasury','bank') and code !~ '^F-'
      and (center_id = p_center or (center_id is null and private.has_permission('finance.post_entry',null)))
    for update;
  if not found then perform private.raise_error('validation_failed','{"reason":"finance_opening_account"}'); end if;
  if exists (select 1 from public.finance_receipts where method = 'opening' and center_id = p_center and account_id = a.id) then
    perform private.raise_error('duplicate','{"reason":"finance_opening_duplicate"}');
  end if;

  if p_mode = 'existing' then
    -- Reserve only funds already accounted for at the opening date and still free today.
    -- The account lock also serializes reservations from different centers in a shared cashbox.
    select coalesce(sum(l.debit-l.credit),0),
      coalesce(sum(l.debit-l.credit) filter (where j.entry_date <= p_on),0)
      into v_booked,v_reconciled
      from public.journal_lines l join public.journal_entries j on j.id = l.entry_id
      where l.account_id = a.id and j.entry_date <= v_today;
    select coalesce(sum(remaining),0),coalesce(sum(remaining) filter (where received_on <= p_on),0)
      into v_reserved,v_reserved_on from public.finance_receipts where account_id = a.id and remaining > 0;
    if p_amount > least(v_booked - v_reserved,v_reconciled - v_reserved_on) then
      perform private.raise_error('invalid_state','{"reason":"finance_opening_unavailable"}');
    end if;
  else
    perform private.finance_check_period(p_center,p_on);
    insert into public.accounts(code,name,type,currency)
      values ('3000-' || p_currency,'رأس المال والأرصدة الافتتاحية','equity',p_currency)
      on conflict (code) do nothing;
    select id into v_equity from public.accounts where code = '3000-' || p_currency and type = 'equity'
      and currency = p_currency and active;
    if not found then perform private.raise_error('invalid_state','{"reason":"finance_opening_equity"}'); end if;
  end if;

  insert into public.finance_receipts(operation,center_id,received_on,amount,remaining,currency,method,
    account_id,entered_by,opening_mode,opening_reference)
  values (p_operation,p_center,p_on,p_amount,p_amount,p_currency,'opening',a.id,v_actor,p_mode,v_reference)
  returning * into v;
  if v_equity is not null then
    e := private.insert_journal_entry(p_on,p_currency,'رصيد افتتاحي ' || v.number,
      jsonb_build_array(jsonb_build_object('account_id',a.id,'debit',p_amount),
        jsonb_build_object('account_id',v_equity,'credit',p_amount,'memo',left(v_reference,300))),
      null,null,'finance_opening',v.id);
    update public.finance_receipts set entry_id = e.id where id = v.id returning * into v;
  end if;
  if p_quote is not null or p_rates is not null then
    return private.record_finance_receipt(v.id,null,p_center,null,null,null,null,null,p_quote,p_rates,p_source,p_reason);
  end if;
  return to_jsonb(v);
end
$$;

create function public.record_finance_opening(p_center uuid,p_account uuid,p_currency text,p_amount numeric,
  p_on date,p_mode text,p_reference text,p_operation uuid,p_quote uuid default null,
  p_rates jsonb default null,p_source text default null,p_reason text default null)
returns jsonb language sql security invoker set search_path = '' as $$
  select private.record_finance_opening(p_center,p_account,p_currency,p_amount,p_on,p_mode,
    p_reference,p_operation,p_quote,p_rates,p_source,p_reason)
$$;
revoke all on function private.record_finance_opening(uuid,uuid,text,numeric,date,text,text,uuid,uuid,jsonb,text,text),
  public.record_finance_opening(uuid,uuid,text,numeric,date,text,text,uuid,uuid,jsonb,text,text) from public,anon;
grant execute on function private.record_finance_opening(uuid,uuid,text,numeric,date,text,text,uuid,uuid,jsonb,text,text),
  public.record_finance_opening(uuid,uuid,text,numeric,date,text,text,uuid,uuid,jsonb,text,text) to authenticated;
