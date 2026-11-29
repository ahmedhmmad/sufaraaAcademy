alter table public.finance_receipts add column opening_reversed boolean not null default false,
  add constraint finance_academy_opening_reversed_check check (
    not opening_reversed or (method='opening' and center_id is null and remaining=0)
  );
drop index public.finance_receipts_academy_opening_account;
create unique index finance_receipts_academy_opening_account on public.finance_receipts(account_id)
  where method='opening' and center_id is null and not opening_reversed;

create or replace function private.finance_reverse_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.journal_entries e where e.id = new.reverses_id and
    (e.source_type in ('finance_payroll','finance_academy_transfer_reversal','finance_academy_receipt_reversal')
     or (e.source_type in ('finance_receipt','finance_opening') and not (new.source_type is not distinct from 'finance_academy_receipt_reversal'
       and exists (select 1 from public.finance_academy_receipt_reversals x where x.id = new.source_id and x.receipt_id = e.source_id)))
     or (e.source_type = 'finance_voucher' and not (new.source_type is not distinct from 'finance_voucher_reversal'
       and exists (select 1 from public.finance_voucher_reversals x where x.id = new.source_id and x.voucher_id = e.source_id)))
     or (e.source_type = 'finance_academy_transfer' and not (new.source_type is not distinct from 'finance_academy_transfer_reversal'
       and exists (select 1 from public.finance_academy_transfer_reversals x where x.id = new.source_id and x.transfer_id = e.source_id))))) then
    perform private.raise_error('invalid_state','{"reason":"finance_linked_entry"}');
  end if;
  return new;
end
$$;

create function private.reverse_finance_academy_lot(p_id uuid,p_reason text,p_opening boolean) returns jsonb
language plpgsql set search_path = '' as $$
declare v_receipt public.finance_receipts;
declare v_reversal public.finance_academy_receipt_reversals;
declare v_on date := private.finance_today(null);
declare v_lines jsonb;
declare v_source_type text;
begin
  if not private.has_permission('finance.reverse',null) then perform private.raise_error('forbidden'); end if;
  p_reason := btrim(coalesce(p_reason,''));
  if length(p_reason) not between 3 and 400 then
    perform private.raise_error('validation_failed','{"fields":["reason"]}');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:academy',0));
  select * into v_receipt from public.finance_receipts where id=p_id and center_id is null
    and (case when p_opening then method='opening' else method in ('cash','bank','card','electronic','other') end)
    for update;
  if not found then perform private.raise_error('not_found'); end if;
  select * into v_reversal from public.finance_academy_receipt_reversals where receipt_id=p_id;
  if found then return to_jsonb(v_reversal); end if;

  if v_receipt.remaining<>v_receipt.amount or private.finance_academy_receipt_used(p_id) then
    perform private.raise_error('invalid_state','{"reason":"finance_receipt_reverse_used"}');
  end if;
  -- Existing balances release only the reserved lot and leave the ledger alone.
  if not p_opening then
    v_source_type := 'finance_receipt';
  elsif v_receipt.opening_mode='equity' then
    v_source_type := 'finance_opening';
  elsif v_receipt.opening_mode is distinct from 'existing' or v_receipt.entry_id is not null then
    perform private.raise_error('invalid_state','{"reason":"finance_receipt_reverse_integrity"}');
  end if;
  perform 1 from public.accounts where id=v_receipt.account_id and center_id is null
    and (active or v_source_type is null) and type='asset' and subtype in ('treasury','bank')
    and currency=v_receipt.currency for update;
  if not found or (v_source_type is not null and not exists (
    select 1 from public.journal_entries e join public.journal_lines l on l.entry_id=e.id
    where e.id=v_receipt.entry_id and e.source_id=p_id and e.source_type=v_source_type
      and e.currency=v_receipt.currency and l.account_id=v_receipt.account_id and l.debit=v_receipt.amount and l.credit=0
      and not exists (select 1 from public.journal_entries rev where rev.reverses_id=e.id)
  )) then
    perform private.raise_error('invalid_state','{"reason":"finance_receipt_reverse_integrity"}');
  end if;

  update public.finance_receipts set remaining=0,opening_reversed=p_opening where id=p_id;
  insert into public.finance_academy_receipt_reversals(receipt_id,reason,reversed_by,reversed_on)
    values (p_id,p_reason,auth.uid(),v_on) returning * into v_reversal;
  if v_source_type is not null then
    select jsonb_agg(jsonb_build_object('account_id',l.account_id,'debit',l.credit,'credit',l.debit)
      order by l.account_id,l.id) into v_lines from public.journal_lines l where l.entry_id=v_receipt.entry_id;
    perform private.insert_journal_entry(v_on,v_receipt.currency,
      (case when p_opening then 'عكس رصيد افتتاحي للأكاديمية ' else 'عكس إيراد الأكاديمية ' end) || v_receipt.number || ' · ' || p_reason,
      v_lines,null,v_receipt.entry_id,'finance_academy_receipt_reversal',v_reversal.id);
  end if;
  return to_jsonb(v_reversal);
end
$$;
revoke all on function private.reverse_finance_academy_lot(uuid,text,boolean) from public,anon,authenticated;

create or replace function private.reverse_finance_academy_receipt(p_id uuid,p_reason text) returns jsonb
language sql security definer set search_path = '' as $$
  select private.reverse_finance_academy_lot(p_id,p_reason,false)
$$;

create function private.reverse_finance_academy_opening(p_id uuid,p_reason text) returns jsonb
language sql security definer set search_path = '' as $$
  select private.reverse_finance_academy_lot(p_id,p_reason,true)
$$;
create function public.reverse_finance_academy_opening(p_id uuid,p_reason text) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.reverse_finance_academy_opening(p_id,p_reason)
$$;
revoke all on function private.reverse_finance_academy_opening(uuid,text),
  public.reverse_finance_academy_opening(uuid,text) from public,anon;
grant execute on function private.reverse_finance_academy_opening(uuid,text),
  public.reverse_finance_academy_opening(uuid,text) to authenticated;

create or replace function private.record_finance_opening(p_center uuid,p_account uuid,p_currency text,p_amount numeric,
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
  if not private.has_permission('finance.post_entry',p_center) then
    perform private.raise_error('forbidden');
  end if;
  if p_center is null then
    v_today := private.finance_today(null);
  else
    select private.finance_center_date(c.id) into v_today from public.centers c where c.id = p_center and c.active;
  end if;
  if v_today is null or p_on is null or not isfinite(p_on) or p_on > v_today or p_operation is null
    or not private.finance_supported(p_currency)
    or p_amount is null or not (p_amount between 0.01 and 999999999999.99) or p_amount <> round(p_amount,2)
    or p_mode is null or p_mode not in ('existing','equity')
    or v_reference is null or length(v_reference) not between 3 and 500 then
    perform private.raise_error('validation_failed','{"fields":["date","amount","currency","reference"]}');
  end if;

  -- Match the lock order used by receipt entry and voucher spending.
  perform pg_advisory_xact_lock(hashtextextended('finance-receipt:' || v_actor || ':' || p_operation,0));
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || coalesce(p_center::text,'academy'),0));
  select * into v from public.finance_receipts where entered_by = v_actor and operation = p_operation;
  if found then
    if v.method <> 'opening' or v.center_id is distinct from p_center or v.account_id is distinct from p_account
      or v.currency <> p_currency or v.amount <> p_amount or v.received_on <> p_on
      or v.opening_mode <> p_mode or v.opening_reference <> v_reference then
      perform private.raise_error('idempotency_key_reused');
    end if;
    return to_jsonb(v);
  end if;

  select * into a from public.accounts
    where id = p_account and active and type = 'asset' and currency = p_currency
      and subtype in ('treasury','bank') and code !~ '^F-'
      and center_id is not distinct from p_center
    for update;
  if not found then perform private.raise_error('validation_failed','{"reason":"finance_opening_account"}'); end if;
  if exists (select 1 from public.finance_receipts where method = 'opening' and center_id is not distinct from p_center and account_id = a.id and not opening_reversed) then
    perform private.raise_error('duplicate','{"reason":"finance_opening_duplicate"}');
  end if;

  if p_mode = 'existing' then
    -- Reserve only funds already accounted for at the opening date and still free today.
    -- Include historical center reservations on the same account.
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
    e := private.insert_journal_entry(p_on,p_currency,(case when p_center is null then 'رصيد افتتاحي للأكاديمية ' else 'رصيد افتتاحي ' end) || v.number,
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

create or replace function private.finance_academy_receipt_reversal_metadata(p_ids uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(r.id,jsonb_build_object(
    'can_reverse',private.has_permission('finance.reverse',null),
    'used',case when x.id is null and private.has_permission('finance.reverse',null)
      then r.remaining<>r.amount or private.finance_academy_receipt_used(r.id) else false end,
    'reversal',case when x.id is not null then jsonb_build_object(
      'reason',x.reason,'date',x.reversed_on,'actor',p.full_name,
      'entries',coalesce((select jsonb_agg(jsonb_build_object('number',e.number,'currency',e.currency) order by e.number)
        from public.journal_entries e where e.source_type='finance_academy_receipt_reversal' and e.source_id=x.id),'[]'))
      end)),'{}')
  from public.finance_receipts r
  left join public.finance_academy_receipt_reversals x on x.receipt_id=r.id
  left join public.profiles p on p.id=x.reversed_by
  where r.id=any(p_ids) and r.center_id is null and r.method in ('cash','bank','card','electronic','other','opening')
    and private.has_permission('finance.read',null)
$$;
