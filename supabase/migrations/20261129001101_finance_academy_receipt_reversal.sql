create table public.finance_academy_receipt_reversals (
  id uuid primary key default gen_random_uuid(),
  receipt_id uuid not null unique references public.finance_receipts,
  reason text not null check (length(btrim(reason)) between 3 and 400),
  reversed_by uuid not null references public.profiles,
  reversed_at timestamptz not null default now(),
  reversed_on date not null
);
alter table public.finance_academy_receipt_reversals enable row level security;
alter table public.finance_academy_receipt_reversals force row level security;
revoke all on public.finance_academy_receipt_reversals from anon,authenticated;
create trigger trg_audit after insert on public.finance_academy_receipt_reversals
  for each row execute function private.audit_row();

create index finance_voucher_allocations_receipt on public.finance_vouchers using gin (allocations jsonb_path_ops);
create index finance_voucher_reversal_allocations_receipt on public.finance_voucher_reversals using gin (allocations jsonb_path_ops);
create index finance_academy_transfer_source_receipt on public.finance_academy_transfers using gin (source_lots jsonb_path_ops);
create index finance_academy_receipt_reversal_entries on public.journal_entries(source_id)
  where source_type='finance_academy_receipt_reversal';

-- Restoring a lot does not erase its previous use. Transfers retain source_lots
-- and voucher reversals retain allocations after the voucher itself clears them.
create function private.finance_academy_receipt_used(p_id uuid) returns boolean
language sql stable set search_path = '' as $$
  with ref as (select jsonb_build_array(jsonb_build_object('receipt_id',p_id)) item)
  select exists (select 1 from public.finance_academy_transfers t, ref where t.source_lots @> ref.item)
    or exists (select 1 from public.finance_vouchers v, ref where v.allocations @> ref.item)
    or exists (select 1 from public.finance_voucher_reversals x, ref where x.allocations @> ref.item)
$$;
revoke all on function private.finance_academy_receipt_used(uuid) from public,anon,authenticated;

create or replace function private.finance_reverse_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.journal_entries e where e.id = new.reverses_id and
    (e.source_type in ('finance_payroll','finance_opening','finance_academy_transfer_reversal','finance_academy_receipt_reversal')
     or (e.source_type = 'finance_receipt' and not (new.source_type is not distinct from 'finance_academy_receipt_reversal'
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

create function private.reverse_finance_academy_receipt(p_id uuid,p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_receipt public.finance_receipts;
declare v_reversal public.finance_academy_receipt_reversals;
declare v_on date := private.finance_today(null);
declare v_lines jsonb;
begin
  if not private.has_permission('finance.reverse',null) then perform private.raise_error('forbidden'); end if;
  p_reason := btrim(coalesce(p_reason,''));
  if length(p_reason) not between 3 and 400 then
    perform private.raise_error('validation_failed','{"fields":["reason"]}');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:academy',0));
  select * into v_receipt from public.finance_receipts where id=p_id and center_id is null
    and method in ('cash','bank','card','electronic','other') for update;
  if not found then perform private.raise_error('not_found'); end if;
  select * into v_reversal from public.finance_academy_receipt_reversals where receipt_id=p_id;
  if found then return to_jsonb(v_reversal); end if;

  if v_receipt.remaining<>v_receipt.amount or private.finance_academy_receipt_used(p_id) then
    perform private.raise_error('invalid_state','{"reason":"finance_receipt_reverse_used"}');
  end if;
  perform 1 from public.accounts where id=v_receipt.account_id and center_id is null and active and type='asset'
    and subtype in ('treasury','bank') and currency=v_receipt.currency for update;
  if not found or not exists (
    select 1 from public.journal_entries e join public.journal_lines l on l.entry_id=e.id
    where e.id=v_receipt.entry_id and e.source_id=p_id and e.source_type='finance_receipt'
      and e.currency=v_receipt.currency and l.account_id=v_receipt.account_id and l.debit=v_receipt.amount and l.credit=0
      and not exists (select 1 from public.journal_entries rev where rev.reverses_id=e.id)
  ) then
    perform private.raise_error('invalid_state','{"reason":"finance_receipt_reverse_integrity"}');
  end if;

  select jsonb_agg(jsonb_build_object('account_id',l.account_id,'debit',l.credit,'credit',l.debit)
    order by l.account_id,l.id) into v_lines from public.journal_lines l where l.entry_id=v_receipt.entry_id;
  update public.finance_receipts set remaining=0 where id=p_id;
  insert into public.finance_academy_receipt_reversals(receipt_id,reason,reversed_by,reversed_on)
    values (p_id,p_reason,auth.uid(),v_on) returning * into v_reversal;
  perform private.insert_journal_entry(v_on,v_receipt.currency,'عكس إيراد الأكاديمية ' || v_receipt.number || ' · ' || p_reason,
    v_lines,null,v_receipt.entry_id,'finance_academy_receipt_reversal',v_reversal.id);
  return to_jsonb(v_reversal);
end
$$;

create function public.reverse_finance_academy_receipt(p_id uuid,p_reason text) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.reverse_finance_academy_receipt(p_id,p_reason)
$$;
revoke all on function private.reverse_finance_academy_receipt(uuid,text),
  public.reverse_finance_academy_receipt(uuid,text) from public,anon;
grant execute on function private.reverse_finance_academy_receipt(uuid,text),
  public.reverse_finance_academy_receipt(uuid,text) to authenticated;

create or replace function private.record_finance_receipt(p_id uuid, p_operation uuid, p_center uuid, p_on date,
  p_amount numeric, p_currency text, p_method text, p_account uuid, p_quote uuid, p_rates jsonb,
  p_source text, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_receipts;
declare q public.finance_fx_quotes;
declare v_account uuid;
declare v_income uuid;
declare e public.journal_entries;
declare v_actor uuid := auth.uid();
begin
  if not private.has_permission('finance.post_entry', p_center) then perform private.raise_error('forbidden'); end if;
  if p_center is not null and not exists (select 1 from public.centers where id=p_center and active) then
    perform private.raise_error('not_found');
  end if;
  if p_id is null and p_operation is not null then
    perform pg_advisory_xact_lock(hashtextextended('finance-receipt:' || v_actor || ':' || p_operation, 0));
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || coalesce(p_center::text,'academy'), 0));
  if p_id is null then
    select * into v from public.finance_receipts where entered_by = v_actor and operation = p_operation;
    if found then
      if v.center_id is distinct from p_center or v.method = 'opening' then perform private.raise_error('idempotency_key_reused'); end if;
      return to_jsonb(v);
    end if;
    if p_operation is null or p_on is null or p_on > coalesce(private.finance_center_date(p_center),private.finance_today(null)) or not isfinite(p_on)
      or not private.finance_supported(p_currency) or p_amount is null
      or not (p_amount between 0.01 and 999999999999.99) or p_amount <> round(p_amount, 2)
      or not coalesce(p_method in ('cash','bank','card','electronic','other'), false) then
      perform private.raise_error('validation_failed', '{"fields":["amount","currency","date"]}');
    end if;
    perform private.finance_check_period(p_center, p_on);
    v_account := private.finance_receipt_cashbox(p_center,p_currency,p_account);
    if p_center is null then
      select id into v_income from public.accounts where code='4300-' || p_currency and active
        and center_id is null and type='income' and currency=p_currency;
      if not found then perform private.raise_error('not_found'); end if;
    else
      v_income := private.finance_chart(p_center,p_currency,'4200');
    end if;
    insert into public.finance_receipts (operation, center_id, received_on, amount, remaining, currency, method, account_id, entered_by)
    values (p_operation, p_center, p_on, p_amount, p_amount, p_currency, p_method, v_account, v_actor) returning * into v;
    e := private.insert_journal_entry(p_on, p_currency, (case when p_center is null then 'إيراد الأكاديمية ' else 'توريد ' end) || v.number,
      jsonb_build_array(jsonb_build_object('account_id',v_account,'debit',p_amount),
        jsonb_build_object('account_id',v_income,'credit',p_amount)),
      null, null, 'finance_receipt', v.id);
    update public.finance_receipts set entry_id = e.id where id = v.id returning * into v;
  else
    select * into v from public.finance_receipts where id = p_id and center_id is not distinct from p_center for update;
    if not found then perform private.raise_error('not_found'); end if;
    if exists (select 1 from public.finance_academy_receipt_reversals where receipt_id=v.id) then
      perform private.raise_error('invalid_state','{"reason":"finance_receipt_reversed"}');
    end if;
    if v.rates is not null then return to_jsonb(v); end if;
  end if;
  if p_quote is not null then
    select * into q from public.finance_fx_quotes where id = p_quote and rate_date = v.received_on;
    if not found or not private.finance_valid_rates(q.rates) then
      perform private.raise_error('validation_failed', '{"reason":"finance_rate_date"}');
    end if;
    p_rates := q.rates;
    p_source := 'Frankfurter v2';
    p_reason := null;
  elsif p_rates is not null then
    if not private.has_permission('fx.manage', p_center) then perform private.raise_error('forbidden'); end if;
    if not private.finance_valid_rates(p_rates) or length(btrim(coalesce(p_source,''))) not between 2 and 200
      or length(btrim(coalesce(p_reason,''))) not between 3 and 500 then
      perform private.raise_error('validation_failed', '{"reason":"finance_manual_rate"}');
    end if;
  elsif p_id is not null then
    perform private.raise_error('validation_failed', '{"reason":"finance_rate_date"}');
  end if;
  if p_rates is not null then
    update public.finance_receipts set rates = p_rates, quote_id = p_quote, rate_source = btrim(p_source),
      rate_reason = btrim(p_reason), rate_by = v_actor, rate_at = now() where id = v.id returning * into v;
  end if;
  return to_jsonb(v);
end
$$;

create function private.finance_academy_receipt_reversal_metadata(p_ids uuid[]) returns jsonb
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
  where r.id=any(p_ids) and r.center_id is null and r.method in ('cash','bank','card','electronic','other')
    and private.has_permission('finance.read',null)
$$;
revoke all on function private.finance_academy_receipt_reversal_metadata(uuid[]) from public,anon;
grant execute on function private.finance_academy_receipt_reversal_metadata(uuid[]) to authenticated;

create or replace function public.finance_workflows(p_tab text,p_center uuid default null,p_from date default null,p_to date default null,
  p_currency text default null,p_status text default null) returns jsonb
language plpgsql stable security invoker set search_path = '' as $$
declare v_data jsonb := private.finance_workflows(p_center,p_from,p_to,p_currency,p_status,p_tab);
begin
  if p_tab in ('revenue','academy-revenue') then
    return v_data || jsonb_build_object('receipt_reversal_metadata',private.finance_academy_receipt_reversal_metadata(
      array(select (r->>'id')::uuid from jsonb_array_elements(v_data->'receipts') r)));
  elsif p_tab in ('expenses','academy-expenses') then
    return v_data || jsonb_build_object('voucher_metadata',private.finance_voucher_metadata(
      array(select (v->>'id')::uuid from jsonb_array_elements(v_data->'vouchers') v)));
  end if;
  return v_data;
end
$$;
