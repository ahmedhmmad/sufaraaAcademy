alter table public.finance_receipts drop constraint finance_receipts_method_check,
  add constraint finance_receipts_method_check check (method in ('cash','bank','card','electronic','other','opening','transfer'));

create table public.finance_academy_transfers (
  id uuid primary key default gen_random_uuid(),
  number bigint generated always as identity unique,
  operation uuid not null,
  entered_by uuid not null references public.profiles,
  entered_at timestamptz not null default now(),
  transfer_date date not null,
  source_account_id uuid not null references public.accounts,
  destination_account_id uuid not null references public.accounts,
  source_currency text not null,
  destination_currency text not null,
  source_amount numeric(14,2) not null check (source_amount > 0),
  destination_amount numeric(14,2) not null check (destination_amount > 0),
  rate numeric not null check (rate > 0),
  quote_id uuid references public.finance_fx_quotes,
  rates jsonb,
  rate_source text not null,
  rate_reason text,
  reference text not null,
  source_lots jsonb not null,
  destination_receipt_id uuid unique references public.finance_receipts,
  unique (entered_by,operation),
  check (source_account_id <> destination_account_id)
);
alter table public.finance_academy_transfers enable row level security;
alter table public.finance_academy_transfers force row level security;
revoke all on public.finance_academy_transfers from anon, authenticated;
create trigger trg_audit after insert or update on public.finance_academy_transfers
  for each row execute function private.audit_row();

create function private.finance_academy_transfer(p_from uuid,p_to uuid,p_on date,p_amount numeric,p_reference text,
  p_operation uuid,p_expected numeric,p_quote uuid,p_rates jsonb,p_source text,p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_actor uuid := auth.uid();
declare v_today date := private.finance_today(null);
declare v_from public.accounts;
declare v_to public.accounts;
declare v_transfer public.finance_academy_transfers;
declare v_quote public.finance_fx_quotes;
declare v_entry public.journal_entries;
declare v_receipt uuid;
declare v_rates jsonb;
declare v_source text;
declare v_reason text;
declare v_rate numeric := 1;
declare v_amount numeric := p_amount;
declare v_available numeric;
declare v_needed numeric := p_amount;
declare v_lots jsonb := '[]';
declare v_take numeric;
declare lot record;
begin
  if not private.has_permission('finance.post_entry',null) then perform private.raise_error('forbidden'); end if;
  p_reference := btrim(p_reference);
  if p_from is null or p_to is null or p_from=p_to or p_on is null or not isfinite(p_on) or p_on>v_today
    or p_amount is null or not (p_amount between 0.01 and 999999999999.99) or p_amount<>round(p_amount,2)
    or p_reference is null or length(p_reference) not between 3 and 500 then
    perform private.raise_error('validation_failed','{"reason":"finance_transfer_fields"}');
  end if;

  if p_operation is not null then
    perform pg_advisory_xact_lock(hashtextextended('finance-center:academy',0));
  end if;
  select * into v_from from public.accounts where id=p_from;
  select * into v_to from public.accounts where id=p_to;
  if v_from.id is null or v_to.id is null or v_from.center_id is not null or v_to.center_id is not null
    or v_from.type<>'asset' or v_to.type<>'asset' or v_from.subtype not in ('treasury','bank') or v_to.subtype not in ('treasury','bank')
    or v_from.code ~ '^F-' or v_to.code ~ '^F-' or not private.finance_supported(v_from.currency)
    or not private.finance_supported(v_to.currency) then
    perform private.raise_error('validation_failed','{"reason":"finance_transfer_cashbox"}');
  end if;

  if p_quote is not null and p_rates is not null then
    perform private.raise_error('validation_failed','{"reason":"finance_transfer_rate"}');
  elsif p_quote is not null then
    select * into v_quote from public.finance_fx_quotes where id=p_quote and rate_date=p_on;
    if not found or not private.finance_valid_rates(v_quote.rates) then
      perform private.raise_error('validation_failed','{"reason":"finance_rate_date"}');
    end if;
    v_rates := v_quote.rates;
    v_source := 'Frankfurter v2';
  elsif p_rates is not null then
    if not private.has_permission('fx.manage',null) then perform private.raise_error('forbidden'); end if;
    v_source := btrim(p_source);
    v_reason := btrim(p_reason);
    if not private.finance_valid_rates(p_rates) or length(coalesce(v_source,'')) not between 2 and 200
      or length(coalesce(v_reason,'')) not between 3 and 500 then
      perform private.raise_error('validation_failed','{"reason":"finance_manual_rate"}');
    end if;
    v_rates := p_rates;
  elsif v_from.currency<>v_to.currency then
    perform private.raise_error('validation_failed','{"reason":"finance_transfer_rate"}');
  else
    v_source := 'العملة نفسها';
  end if;

  if v_from.currency<>v_to.currency then
    v_rate := round((v_rates->>v_to.currency)::numeric * 1.000000000000000000000000000000 /
      (v_rates->>v_from.currency)::numeric,24);
    v_amount := round(p_amount * (v_rates->>v_to.currency)::numeric * 1.000000000000000000000000000000 /
      (v_rates->>v_from.currency)::numeric,2);
    if not (v_amount between 0.01 and 999999999999.99) then
      perform private.raise_error('validation_failed','{"reason":"finance_transfer_result"}');
    end if;
  end if;

  if p_operation is not null then
    select * into v_transfer from public.finance_academy_transfers where entered_by=v_actor and operation=p_operation;
    if found then
      if v_transfer.source_account_id<>p_from or v_transfer.destination_account_id<>p_to
        or v_transfer.transfer_date<>p_on or v_transfer.source_amount<>p_amount or v_transfer.reference<>p_reference
        or v_transfer.quote_id is distinct from p_quote or v_transfer.rates is distinct from v_rates
        or v_transfer.rate_source<>v_source or v_transfer.rate_reason is distinct from v_reason
        or v_transfer.destination_amount is distinct from p_expected then
        perform private.raise_error('idempotency_key_reused');
      end if;
      return to_jsonb(v_transfer);
    end if;
    if p_expected is distinct from v_amount then
      perform private.raise_error('conflict','{"reason":"finance_transfer_plan"}');
    end if;
    perform 1 from public.accounts where id in (p_from,p_to) order by id for update;
    if not exists (select 1 from public.accounts where id=p_from and active and center_id is null and currency=v_from.currency
        and type='asset' and subtype in ('treasury','bank') and code !~ '^F-')
      or not exists (select 1 from public.accounts where id=p_to and active and center_id is null and currency=v_to.currency
        and type='asset' and subtype in ('treasury','bank') and code !~ '^F-') then
      perform private.raise_error('validation_failed','{"reason":"finance_transfer_cashbox"}');
    end if;
  elsif not (v_from.active and v_to.active) then
    perform private.raise_error('validation_failed','{"reason":"finance_transfer_cashbox"}');
  end if;

  -- Preserve other owners' and future-dated reservations in both dated and current balances.
  with booked as (
    select coalesce(sum(l.debit-l.credit),0) total,
      coalesce(sum(l.debit-l.credit) filter (where j.entry_date<=p_on),0) dated
    from public.journal_lines l join public.journal_entries j on j.id=l.entry_id
    where l.account_id=p_from and j.entry_date<=v_today
  ), reserved as (
    select coalesce(sum(remaining),0) total,
      coalesce(sum(remaining) filter (where received_on<=p_on),0) dated,
      coalesce(sum(remaining) filter (where received_on<=p_on and center_id is null),0) eligible
    from public.finance_receipts where account_id=p_from and remaining>0
  )
  select least(b.total-r.total,b.dated-r.dated)+r.eligible into v_available from booked b cross join reserved r;
  if p_amount>v_available then
    perform private.raise_error('invalid_state','{"reason":"insufficient_balance"}');
  end if;
  if p_operation is null then
    return jsonb_build_object('source_currency',v_from.currency,'destination_currency',v_to.currency,
      'source_amount',p_amount::text,'destination_amount',v_amount::text,'rate',v_rate::text,'rate_source',v_source);
  end if;

  for lot in select id,remaining from public.finance_receipts where account_id=p_from and center_id is null
    and remaining>0 and received_on<=p_on order by received_on,number for update
  loop
    v_take := least(v_needed,lot.remaining);
    update public.finance_receipts set remaining=remaining-v_take where id=lot.id;
    v_lots := v_lots || jsonb_build_array(jsonb_build_object('receipt_id',lot.id,'amount',v_take));
    v_needed := v_needed-v_take;
    exit when v_needed=0;
  end loop;

  insert into public.finance_academy_transfers(operation,entered_by,transfer_date,source_account_id,destination_account_id,
    source_currency,destination_currency,source_amount,destination_amount,rate,quote_id,rates,rate_source,rate_reason,reference,source_lots)
  values(p_operation,v_actor,p_on,p_from,p_to,v_from.currency,v_to.currency,p_amount,v_amount,v_rate,p_quote,v_rates,v_source,v_reason,p_reference,v_lots)
  returning * into v_transfer;
  if v_from.currency<>v_to.currency then
    perform private.insert_journal_entry(p_on,v_from.currency,'مصدر تحويل خزينة الأكاديمية ' || v_transfer.number,
      jsonb_build_array(jsonb_build_object('account_id',private.finance_chart(null,v_from.currency,'1900'),'debit',p_amount),
        jsonb_build_object('account_id',p_from,'credit',p_amount)),null,null,'finance_academy_transfer',v_transfer.id);
  end if;
  v_entry := private.insert_journal_entry(p_on,v_to.currency,'تحويل خزينة الأكاديمية ' || v_transfer.number,
    jsonb_build_array(jsonb_build_object('account_id',p_to,'debit',v_amount),
      jsonb_build_object('account_id',case when v_from.currency=v_to.currency then p_from
        else private.finance_chart(null,v_to.currency,'1900') end,'credit',v_amount)),
    null,null,'finance_academy_transfer',v_transfer.id);
  insert into public.finance_receipts(operation,center_id,received_on,amount,remaining,currency,method,account_id,entered_by,
    entry_id,rates,quote_id,rate_source,rate_reason,rate_by,rate_at)
  values(v_transfer.id,null,p_on,v_amount,v_amount,v_to.currency,'transfer',p_to,v_actor,v_entry.id,v_rates,p_quote,
    case when v_rates is not null then v_source end,v_reason,case when v_rates is not null then v_actor end,
    case when v_rates is not null then now() end) returning id into v_receipt;
  update public.finance_academy_transfers set destination_receipt_id=v_receipt where id=v_transfer.id returning * into v_transfer;
  return to_jsonb(v_transfer);
end
$$;

create function public.finance_academy_transfer(p_from uuid,p_to uuid,p_on date,p_amount numeric,p_reference text,
  p_operation uuid default null,p_expected numeric default null,p_quote uuid default null,p_rates jsonb default null,
  p_source text default null,p_reason text default null) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.finance_academy_transfer(p_from,p_to,p_on,p_amount,p_reference,p_operation,p_expected,p_quote,p_rates,p_source,p_reason)
$$;
revoke all on function private.finance_academy_transfer(uuid,uuid,date,numeric,text,uuid,numeric,uuid,jsonb,text,text),
  public.finance_academy_transfer(uuid,uuid,date,numeric,text,uuid,numeric,uuid,jsonb,text,text) from public,anon;
grant execute on function private.finance_academy_transfer(uuid,uuid,date,numeric,text,uuid,numeric,uuid,jsonb,text,text),
  public.finance_academy_transfer(uuid,uuid,date,numeric,text,uuid,numeric,uuid,jsonb,text,text) to authenticated;

create function private.finance_academy_transfer_data() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.has_permission('finance.read',null) then perform private.raise_error('forbidden'); end if;
  return jsonb_build_object(
    'today',private.finance_today(null),
    'can_record',private.has_permission('finance.post_entry',null),
    'can_manual',private.has_permission('fx.manage',null),
    'accounts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'currency',currency) order by currency,name)
      from public.accounts where active and center_id is null and type='asset' and subtype in ('treasury','bank')
        and code !~ '^F-' and private.finance_supported(currency)),'[]'),
    'transfers',coalesce((select jsonb_agg(jsonb_build_object(
      'id',t.id,'number',t.number,'date',t.transfer_date,'source',f.name,'destination',d.name,
      'source_currency',t.source_currency,'destination_currency',t.destination_currency,
      'source_amount',t.source_amount::text,'destination_amount',t.destination_amount::text,'rate',t.rate::text,
      'rate_source',t.rate_source,'reference',t.reference,'receipt_id',r.id,'rates_fixed',r.rates is not null
    ) order by t.transfer_date desc,t.number desc)
      from public.finance_academy_transfers t join public.accounts f on f.id=t.source_account_id
      join public.accounts d on d.id=t.destination_account_id join public.finance_receipts r on r.id=t.destination_receipt_id),'[]'));
end
$$;
create function public.finance_academy_transfer_data() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select private.finance_academy_transfer_data()
$$;
revoke all on function private.finance_academy_transfer_data(), public.finance_academy_transfer_data() from public,anon;
grant execute on function private.finance_academy_transfer_data(), public.finance_academy_transfer_data() to authenticated;

create or replace function private.finance_reverse_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.journal_entries e where e.id = new.reverses_id and
    (e.source_type in ('finance_receipt','finance_payroll','finance_opening','finance_academy_transfer')
     or (e.source_type = 'finance_voucher' and not (new.source_type is not distinct from 'finance_voucher_reversal'
       and exists (select 1 from public.finance_voucher_reversals x where x.id = new.source_id and x.voucher_id = e.source_id))))) then
    perform private.raise_error('invalid_state', '{"reason":"finance_linked_entry"}');
  end if;
  return new;
end
$$;

create or replace function private.finance_workflows(p_center uuid,p_from date,p_to date,p_currency text,p_status text,p_tab text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'centers', coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'today',private.finance_center_date(c.id),
      'can_record',private.has_permission('finance.post_entry',c.id),'can_manual',private.has_permission('fx.manage',c.id),
      'can_create',private.has_permission('expenses.create',c.id),'can_decide',private.has_permission('expenses.approve',c.id),
      'can_pay',private.has_permission('finance.pay',private.finance_funding_center(c.id)),
      'treasury_enabled',c.finance_disbursement_enabled,'can_prepare',private.has_permission('payroll.prepare',c.id),
      'can_approve',private.finance_payroll_approver(c.id)) order by c.name)
      from public.centers c where c.active and (private.has_permission('finance.read',c.id) or private.has_permission('payroll.read',c.id))), '[]'),
    'academy', case when private.has_permission('finance.read',null) or private.has_permission('finance.post_entry',null) then
      jsonb_build_object('id','academy','name','الأكاديمية','today',private.finance_today(null),
        'can_record',private.has_permission('finance.post_entry',null),'can_manual',private.has_permission('fx.manage',null),
        'can_create',private.has_permission('expenses.create',null),'can_decide',private.has_permission('expenses.approve',null),
        'can_pay',private.has_permission('finance.pay',null)) end,
    'can_manage_center_treasuries',private.has_permission('centers.manage',null) and private.has_permission('finance.pay',null),
    'academy_cashboxes', case when p_tab in ('revenue','academy-revenue') and p_center is null
      and private.has_permission('finance.read',null) then coalesce((select jsonb_agg(jsonb_build_object(
        'id',a.id,'name',a.name,'currency',a.currency,
        'amount',((select coalesce(sum(l.debit-l.credit),0) from public.journal_lines l where l.account_id=a.id)
          - (select coalesce(sum(r.remaining),0) from public.finance_receipts r where r.account_id=a.id and r.center_id is not null))::text)
        order by a.currency,a.name)
      from public.accounts a where a.center_id is null and a.type='asset' and a.code !~ '^F-'
        and a.subtype in ('treasury','bank') and a.active and (p_currency is null or a.currency=p_currency)), '[]') end,
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'name',a.name,'currency',a.currency,'center_id',a.center_id) order by a.name)
      from public.accounts a where p_tab in ('revenue','academy-revenue') and a.active and a.type='asset' and a.subtype in ('treasury','bank')
        and a.code !~ '^F-' and private.has_permission('finance.post_entry',a.center_id)), '[]'),
    'receipts', coalesce((select jsonb_agg(q order by q.received_on desc,q.number desc) from (
      select r.id,r.number,r.received_on,r.center_id,coalesce(c.name,'الأكاديمية') center,r.amount::text,r.remaining::text,r.currency,r.method,
        a.name account,r.rates,r.rate_source,r.rate_reason,r.rate_at,u.full_name rate_user
      from public.finance_receipts r left join public.centers c on c.id = r.center_id join public.accounts a on a.id = r.account_id
      left join public.profiles u on u.id = r.rate_by
      where p_tab in ('revenue','academy-revenue') and private.has_permission('finance.read',r.center_id) and r.method <> 'transfer'
        and (p_tab <> 'academy-revenue' or r.center_id is null)
        and (p_center is null or r.center_id = p_center) and (p_from is null or r.received_on >= p_from)
        and (p_to is null or r.received_on <= p_to) and (p_currency is null or r.currency = p_currency)
        and (p_status is null or (p_status = 'missing' and r.rates is null) or (p_status = 'fixed' and r.rates is not null))
    ) q), '[]'),
    'balances', coalesce((select jsonb_agg(q order by q.center,q.currency,q.account,q.method) from (
      select r.center_id,coalesce(c.name,'الأكاديمية') center,r.currency,a.name account,r.method,sum(r.remaining)::text amount,
        jsonb_agg(jsonb_build_object('id',r.id,'number',r.number,'amount',r.remaining::text,'date',r.received_on)
          order by r.received_on,r.number) lots
      from public.finance_receipts r left join public.centers c on c.id = r.center_id join public.accounts a on a.id = r.account_id
      where p_tab in ('revenue','academy-revenue') and r.remaining > 0 and a.active and private.has_permission('finance.read',r.center_id)
        and (p_tab <> 'academy-revenue' or r.center_id is null)
        and (p_center is null or r.center_id = p_center) and (p_currency is null or r.currency = p_currency)
      group by r.center_id,c.name,r.currency,a.id,a.name,r.method
    ) q), '[]'),
    'vouchers', coalesce((select jsonb_agg(q order by q.number desc) from (
      select v.id,v.number,v.title,v.center_id,coalesce(c.name,'الأكاديمية') center,v.amounts,v.status,v.kind,v.methods,v.allocations,v.invoice_id,
        (case when v.status in ('paid','awaiting_invoice') then v.paid_from_academy
          else private.finance_funding_center(v.center_id) is null end) funded_by_academy,
        v.created_at,v.decided_at,v.paid_at,v.paid_on,v.finalized_at,
        creator.full_name creator, approver.full_name approver,payer.full_name payer, buyer.full_name buyer,

        r.id request_id,r.number request_number,b.id payroll_id,private.finance_voucher_can_attach(v.id) can_attach,
        coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'name',f.file_name) order by f.uploaded_at,f.id)
          from public.finance_voucher_files f where f.voucher_id = v.id),'[]') files
      from public.finance_vouchers v left join public.centers c on c.id = v.center_id
      left join public.requests r on r.id = v.request_id left join public.finance_payroll b on b.voucher_id = v.id
      left join public.profiles creator on creator.id = v.created_by
      left join public.profiles approver on approver.id = v.decided_by
      left join public.profiles payer on payer.id = v.paid_by
      left join public.profiles buyer on buyer.id = v.finalized_by
      where p_tab in ('expenses','academy-expenses') and private.has_permission('finance.read',v.center_id)
        and (p_tab <> 'academy-expenses' or v.center_id is null)
        and (v.kind <> 'payroll' or private.has_permission('payroll.read',v.center_id) or private.has_permission('finance.pay',v.center_id))
        and (p_center is null or v.center_id = p_center) and (p_currency is null or v.amounts ? p_currency)
        and (p_status is null or v.status = p_status)
        and (p_from is null or coalesce(v.paid_on,v.created_at::date) >= p_from)
        and (p_to is null or coalesce(v.paid_on,v.created_at::date) <= p_to)
    ) q), '[]'),
    'requests', coalesce((select jsonb_agg(q order by q.number) from (
      select r.id,r.number,r.title,r.status,r.approved_total::text amount,c.name center,
        coalesce(r.purchase_currency,c.currency) currency
      from public.requests r join public.centers c on c.id = r.center_id
      where p_tab = 'expenses' and r.status in ('approved','in_execution') and r.approved_total > 0
        and private.finance_supported(coalesce(r.purchase_currency,c.currency))
        and private.has_permission('expenses.create',r.center_id) and private.has_permission('finance.read',r.center_id)
        and (p_center is null or r.center_id = p_center) and (p_currency is null or coalesce(r.purchase_currency,c.currency) = p_currency)
        and (p_status is null or p_status = 'approved')
        and (p_from is null or r.decided_at::date >= p_from) and (p_to is null or r.decided_at::date <= p_to)
        and not exists (select 1 from public.expenses x where x.request_id = r.id)
        and not exists (select 1 from public.finance_vouchers v where v.request_id = r.id)
    ) q), '[]'),
    'payroll', coalesce((select jsonb_agg(to_jsonb(b) || jsonb_build_object('totals',private.finance_payroll_totals(b.rows),
      'voucher_number',v.number,'voucher_status',v.status,
      'can_approve', private.finance_payroll_approver(b.center_id) and auth.uid() <> b.created_by
        and auth.uid() is distinct from b.edited_by and auth.uid() is distinct from b.submitted_by)
      order by b.period desc,b.center_name)
      from public.finance_payroll b left join public.finance_vouchers v on v.id = b.voucher_id
      where p_tab = 'payroll' and (private.has_permission('payroll.read',b.center_id) or private.has_permission('payroll.prepare',b.center_id)
        or private.finance_payroll_approver(b.center_id))
        and (p_center is null or b.center_id = p_center) and (p_status is null or b.status = p_status)
        and (p_from is null or (b.period + interval '1 month')::date > p_from) and (p_to is null or b.period <= p_to)
        and (p_currency is null or private.finance_payroll_totals(b.rows) ? p_currency)), '[]'))
$$;
