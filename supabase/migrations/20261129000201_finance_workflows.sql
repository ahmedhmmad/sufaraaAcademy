-- Historic lots, auditable vouchers and center payroll snapshots.
create table public.finance_fx_quotes (
  id uuid primary key default gen_random_uuid(),
  rate_date date not null,
  rates jsonb not null,
  observations jsonb not null,
  created_at timestamptz not null default now()
);
create table public.finance_receipts (
  id uuid primary key default gen_random_uuid(),
  number bigint generated always as identity unique,
  operation uuid not null,
  center_id uuid not null references public.centers,
  received_on date not null,
  amount numeric(14,2) not null check (amount > 0),
  remaining numeric(14,2) not null check (remaining between 0 and amount),
  currency text not null check (currency in ('ILS','USD','EGP','GBP','EUR')),
  method text not null check (method in ('cash','bank','card','electronic','other')),
  account_id uuid not null references public.accounts,
  rates jsonb,
  quote_id uuid references public.finance_fx_quotes,
  rate_source text,
  rate_reason text,
  rate_by uuid,
  rate_at timestamptz,
  entered_by uuid not null,
  entered_at timestamptz not null default now(),
  entry_id uuid references public.journal_entries,
  unique (entered_by, operation)
);
create index finance_receipts_open on public.finance_receipts (center_id, currency, received_on, number) where remaining > 0;
create index finance_receipts_account on public.finance_receipts (account_id) where remaining > 0;

create table public.finance_vouchers (
  id uuid primary key default gen_random_uuid(),
  number bigint generated always as identity unique,
  operation uuid,
  center_id uuid not null references public.centers,
  title text not null check (length(btrim(title)) between 2 and 200),
  kind text not null check (kind in ('expense','purchase','payroll')),
  request_id uuid unique references public.requests,
  status text not null check (status in ('pending','approved','rejected','awaiting_invoice','paid')),
  amounts jsonb not null,
  allocations jsonb,
  methods text[],
  invoice_id uuid unique references public.request_attachments,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  decided_by uuid,
  decided_at timestamptz,
  paid_by uuid,
  paid_at timestamptz,
  paid_on date,
  finalized_by uuid,
  finalized_at timestamptz,
  unique (created_by, operation),
  check ((kind = 'purchase') = (request_id is not null))
);
create index finance_vouchers_center on public.finance_vouchers (center_id, created_at desc);

alter table public.finance_fx_quotes enable row level security;
alter table public.finance_receipts enable row level security;
alter table public.finance_vouchers enable row level security;
alter table public.finance_fx_quotes force row level security;
alter table public.finance_receipts force row level security;
alter table public.finance_vouchers force row level security;
revoke all on public.finance_fx_quotes, public.finance_receipts, public.finance_vouchers from anon, authenticated;
grant insert, select on public.finance_fx_quotes to service_role;
create trigger trg_audit after insert or update on public.finance_receipts for each row execute function private.audit_row();
create trigger trg_audit after insert or update on public.finance_vouchers for each row execute function private.audit_row();

create function private.finance_supported(p_currency text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(p_currency in ('ILS','USD','EGP','GBP','EUR'), false)
$$;

-- Every observation is units of the quoted currency per one USD.
create function private.finance_valid_rates(p_rates jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(p_rates) = 'object' and (p_rates ->> 'USD')::numeric = 1
    and (select bool_and(coalesce(p_rates ? c and (p_rates ->> c)::numeric between 0.000000000001 and 1000000000000,false))
      from unnest(array['ILS','USD','EGP','GBP','EUR']) c), false)
$$;

create function private.finance_center_date(p_center uuid) returns date
language sql stable set search_path = '' as $$
  select (now() at time zone c.timezone)::date from public.centers c where c.id = p_center
$$;

create function private.finance_check_period(p_center uuid, p_on date) returns void
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.fiscal_periods f join public.centers c on c.id = p_center
    where f.country_code in (c.country_code, 'ALL') and f.year = extract(year from p_on)
      and f.month = extract(month from p_on) and f.status = 'closed') then
    perform private.raise_error('invalid_state', '{"reason":"period_closed"}');
  end if;
end
$$;

-- Reuse existing chart codes where they already exist. The unassigned collection
-- account is center-specific and is only used when a real account was omitted.
create function private.finance_chart(p_center uuid, p_currency text, p_code text) returns uuid
language plpgsql set search_path = '' as $$
declare v_code text;
declare v_id uuid;
begin
  v_code := case when p_code = 'unassigned' then 'F-' || p_currency || '-' || substr(md5(p_center::text), 1, 24)
    else p_code || '-' || p_currency end;
  insert into public.accounts (code, name, type, subtype, currency, center_id)
  values (v_code,
    case p_code when 'unassigned' then 'توريدات بلا حساب محدد' when '4200' then 'توريدات المراكز'
      when '1900' then 'وسيط تحويل العملات' when '2100' then 'رواتب مستحقة'
      when '5100' then 'الرواتب' else 'مصروفات تشغيلية' end,
    case p_code when '4200' then 'income' when '2100' then 'liability'
      when '5100' then 'expense' when '5300' then 'expense' else 'asset' end,
    case p_code when 'unassigned' then 'treasury' when '1900' then 'fx_clearing'
      when '2100' then 'payable_salaries' else 'general' end,
    p_currency, case when p_code = 'unassigned' then p_center end)
  on conflict (code) do nothing;
  select id into v_id from public.accounts where code = v_code and active;
  if v_id is null then perform private.raise_error('not_found'); end if;
  return v_id;
end
$$;

-- Keep legacy journal operations from spending reserved lots or individually
-- reversing the legs of a multi-currency transaction.
create function private.finance_lot_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.finance_receipts where account_id = new.account_id and remaining > 0)
     and (select coalesce(sum(debit-credit),0) from public.journal_lines where account_id = new.account_id)
       < (select sum(remaining) from public.finance_receipts where account_id = new.account_id and remaining > 0) then
    perform private.raise_error('invalid_state', '{"reason":"finance_reserved_balance"}');
  end if;
  return null;
end
$$;
create constraint trigger trg_finance_lot_guard after insert on public.journal_lines
  deferrable initially deferred for each row when (new.credit > 0) execute function private.finance_lot_guard();

create function private.finance_reverse_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.journal_entries where id = new.reverses_id
    and source_type in ('finance_receipt','finance_voucher','finance_payroll')) then
    perform private.raise_error('invalid_state', '{"reason":"finance_linked_entry"}');
  end if;
  return new;
end
$$;
create trigger trg_finance_reverse_guard before insert on public.journal_entries
  for each row when (new.reverses_id is not null) execute function private.finance_reverse_guard();

create function private.record_finance_receipt(p_id uuid, p_operation uuid, p_center uuid, p_on date,
  p_amount numeric, p_currency text, p_method text, p_account uuid, p_quote uuid, p_rates jsonb,
  p_source text, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_receipts;
declare q public.finance_fx_quotes;
declare a public.accounts;
declare e public.journal_entries;
declare v_actor uuid := auth.uid();
begin
  if not private.has_permission('finance.post_entry', p_center) then perform private.raise_error('forbidden'); end if;
  if p_center is null then perform private.raise_error('validation_failed', '{"fields":["center"]}'); end if;
  if p_id is null and p_operation is not null then
    perform pg_advisory_xact_lock(hashtextextended('finance-receipt:' || v_actor || ':' || p_operation, 0));
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || p_center, 0));
  if p_id is null then
    select * into v from public.finance_receipts where entered_by = v_actor and operation = p_operation;
    if found then return to_jsonb(v); end if;
    if p_operation is null or p_on is null or p_on > private.finance_center_date(p_center)
      or not private.finance_supported(p_currency) or p_amount is null
      or not (p_amount between 0.01 and 999999999999.99) or p_amount <> round(p_amount, 2)
      or not coalesce(p_method in ('cash','bank','card','electronic','other'), false) then
      perform private.raise_error('validation_failed', '{"fields":["amount","currency","date"]}');
    end if;
    perform private.finance_check_period(p_center, p_on);
    if p_account is null then p_account := private.finance_chart(p_center, p_currency, 'unassigned'); end if;
    select * into a from public.accounts where id = p_account and active and currency = p_currency
      and subtype in ('treasury','bank') and (center_id is null or center_id = p_center) for update;
    if not found then perform private.raise_error('validation_failed', '{"fields":["account"]}'); end if;
    insert into public.finance_receipts (operation, center_id, received_on, amount, remaining, currency, method, account_id, entered_by)
    values (p_operation, p_center, p_on, p_amount, p_amount, p_currency, p_method, a.id, v_actor) returning * into v;
    e := private.insert_journal_entry(p_on, p_currency, 'توريد ' || v.number,
      jsonb_build_array(jsonb_build_object('account_id',a.id,'debit',p_amount),
        jsonb_build_object('account_id',private.finance_chart(p_center,p_currency,'4200'),'credit',p_amount)),
      null, null, 'finance_receipt', v.id);
    update public.finance_receipts set entry_id = e.id where id = v.id returning * into v;
  else
    select * into v from public.finance_receipts where id = p_id and center_id = p_center for update;
    if not found then perform private.raise_error('not_found'); end if;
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

create function public.record_finance_receipt(p_center uuid, p_id uuid default null, p_operation uuid default null,
  p_on date default null, p_amount numeric default null, p_currency text default null, p_method text default null,
  p_account uuid default null, p_quote uuid default null, p_rates jsonb default null,
  p_source text default null, p_reason text default null) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.record_finance_receipt(p_id,p_operation,p_center,p_on,p_amount,p_currency,p_method,p_account,p_quote,p_rates,p_source,p_reason)
$$;
revoke all on function private.record_finance_receipt(uuid,uuid,uuid,date,numeric,text,text,uuid,uuid,jsonb,text,text),
  public.record_finance_receipt(uuid,uuid,uuid,date,numeric,text,text,uuid,uuid,jsonb,text,text) from public, anon;
grant execute on function private.record_finance_receipt(uuid,uuid,uuid,date,numeric,text,text,uuid,uuid,jsonb,text,text),
  public.record_finance_receipt(uuid,uuid,uuid,date,numeric,text,text,uuid,uuid,jsonb,text,text) to authenticated;
revoke all on function private.finance_supported(text), private.finance_valid_rates(jsonb), private.finance_center_date(uuid),
  private.finance_check_period(uuid,date), private.finance_chart(uuid,text,text), private.finance_lot_guard(), private.finance_reverse_guard()
  from public, anon, authenticated;

-- Optional currency on the existing request flow identifies purchases that need an invoice.
alter table public.requests add column purchase_currency text
  check (purchase_currency in ('ILS','USD','EGP','GBP','EUR'));

create function private.set_purchase_currency(p_id uuid, p_currency text) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.requests;
begin
  select * into r from public.requests where id = p_id for update;
  if not found or not private.can_edit_request(r) or r.status not in ('draft','returned') then
    perform private.raise_error('forbidden');
  end if;
  if p_currency is not null and not private.finance_supported(p_currency) then
    perform private.raise_error('validation_failed', '{"fields":["currency"]}');
  end if;
  update public.requests set purchase_currency = p_currency where id = p_id;
end
$$;
create function public.set_purchase_currency(p_id uuid, p_currency text) returns void
language sql security invoker set search_path = '' as $$ select private.set_purchase_currency(p_id,p_currency) $$;

create function private.finance_request_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.purchase_currency is not null and new.status in ('approved','in_execution','done') and
    (new.approved_total is null or not (new.approved_total between 0.01 and 999999999999.99)
      or round(new.approved_total,2) <> new.approved_total) then
    perform private.raise_error('validation_failed', '{"fields":["amount"]}');
  end if;
  if new.status in ('done','closed','cancelled') and new.status is distinct from old.status
    and (new.purchase_currency is not null or exists (select 1 from public.finance_vouchers where request_id = new.id))
    and not exists (select 1 from public.finance_vouchers where request_id = new.id and status = 'paid') then
    -- Pending purchases can still use the existing cancellation workflow.
    if new.status <> 'cancelled' or exists (select 1 from public.finance_vouchers where request_id = new.id) then
      perform private.raise_error('invalid_state', '{"reason":"finance_invoice_required"}');
    end if;
  end if;
  return new;
end
$$;
create trigger trg_finance_request_guard before update on public.requests
  for each row execute function private.finance_request_guard();

create function private.finance_legacy_expense_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.request_id is not null then
    perform 1 from public.requests where id = new.request_id for update;
    if exists (select 1 from public.requests where id = new.request_id and purchase_currency is not null)
      or exists (select 1 from public.finance_vouchers where request_id = new.request_id) then
      perform private.raise_error('invalid_state', '{"reason":"finance_purchase_voucher"}');
    end if;
  end if;
  return new;
end
$$;
create trigger trg_finance_legacy_expense_guard before insert on public.expenses
  for each row execute function private.finance_legacy_expense_guard();

create function private.save_finance_expense(p_center uuid, p_title text, p_amount numeric, p_currency text,
  p_operation uuid, p_request uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.requests;
declare v public.finance_vouchers;
declare v_actor uuid := auth.uid();
begin
  if p_request is not null then
    select * into r from public.requests where id = p_request for update;
    if not found then perform private.raise_error('not_found'); end if;
    p_center := r.center_id;
  end if;
  if p_center is null or not private.has_permission('expenses.create', p_center) then perform private.raise_error('forbidden'); end if;
  if p_request is not null then
    select * into v from public.finance_vouchers where request_id = p_request;
    if found then return to_jsonb(v); end if;
    if r.status <> 'in_execution' or exists (select 1 from public.expenses where request_id = r.id) then
      perform private.raise_error('invalid_state', '{"reason":"finance_purchase_voucher"}');
    end if;
    p_title := r.title;
    p_amount := r.approved_total;
    select coalesce(r.purchase_currency, c.currency) into p_currency from public.centers c where c.id = p_center;
  else
    if p_operation is null then perform private.raise_error('validation_failed'); end if;
    perform pg_advisory_xact_lock(hashtextextended('finance-expense:' || v_actor || ':' || p_operation, 0));
    select * into v from public.finance_vouchers where created_by = v_actor and operation = p_operation and center_id = p_center;
    if found then return to_jsonb(v); end if;
  end if;
  if p_amount is null or not (p_amount between 0.01 and 999999999999.99) or round(p_amount, 2) <> p_amount
    or not private.finance_supported(p_currency) or length(btrim(coalesce(p_title,''))) not between 2 and 200 then
    perform private.raise_error('validation_failed', '{"fields":["amount","currency","title"]}');
  end if;
  insert into public.finance_vouchers (operation, center_id, title, kind, request_id, status, amounts, created_by, decided_by, decided_at)
  values (p_operation, p_center, btrim(p_title), case when p_request is null then 'expense' else 'purchase' end,
    p_request, case when p_request is null then 'pending' else 'approved' end,
    jsonb_build_object(p_currency,p_amount::text), v_actor, r.decided_by, r.decided_at) returning * into v;
  return to_jsonb(v);
end
$$;

create function private.decide_finance_expense(p_id uuid, p_approve boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
begin
  select * into v from public.finance_vouchers where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('expenses.approve', v.center_id) then perform private.raise_error('forbidden'); end if;
  if v.kind <> 'expense' or v.status <> 'pending' then perform private.raise_error('invalid_state'); end if;
  update public.finance_vouchers set status = case when p_approve then 'approved' else 'rejected' end,
    decided_by = auth.uid(), decided_at = now() where id = p_id returning * into v;
  return to_jsonb(v);
end
$$;

-- Calculate on NUMERIC throughout. Exhaust matching balances first for every
-- requested currency. Group the other lots by equivalent balance and use
-- FIFO within each group. Only the last lot per currency can over-cover.
create function private.finance_allocation(p_center uuid, p_amounts jsonb, p_on date) returns jsonb
language plpgsql stable set search_path = '' as $$
declare v_target record;
declare lot record;
declare v_need numeric;
declare v_native numeric;
declare v_exact numeric;
declare v_applied numeric;
declare v_factor numeric;
declare v_left jsonb := p_amounts;
declare v_used jsonb := '{}';
declare v_rows jsonb := '[]';
declare v_phase int;
begin
  for v_phase in 1..2 loop
    for v_target in select key as currency, value::numeric as amount from jsonb_each_text(v_left) order by key loop
      v_need := v_target.amount;
      if v_need <= 0 then continue; end if;
      for lot in
        with eligible as (
          select r.id, r.number, r.currency, r.method, r.received_on, r.rate_source, r.account_id,
            a.name account, r.rates,
            r.remaining - coalesce((v_used ->> r.id::text)::numeric,0) available,
            case when r.currency = v_target.currency then 1::numeric
              else (r.rates ->> v_target.currency)::numeric end numerator,
            case when r.currency = v_target.currency then 1::numeric
              else (r.rates ->> r.currency)::numeric end denominator
          from public.finance_receipts r join public.accounts a on a.id = r.account_id
          where r.center_id = p_center and r.remaining > 0 and r.received_on <= p_on and a.active
            and ((v_phase = 1 and r.currency = v_target.currency) or
              (v_phase = 2 and r.currency <> v_target.currency and r.rates is not null))
        )
        select *, sum(available * numerator * 1.000000000000000000000000000000 / denominator) over (partition by currency) group_value
        from eligible where available > 0
        order by group_value, currency, received_on, number
      loop
        -- Ceiling in source minor units, comparing both sides before division.
        if lot.available * lot.numerator <= v_need * lot.denominator then
          v_native := lot.available;
        else
          v_factor := v_need * lot.denominator * 100;
          v_native := (div(v_factor, lot.numerator) +
            case when mod(v_factor, lot.numerator) > 0 then 1 else 0 end) / 100;
        end if;
        -- Keep the entire working precision of the two archived rate legs.
        v_exact := round(v_native * lot.numerator * 1.000000000000000000000000000000 / lot.denominator, 24);
        v_applied := least(v_need, v_exact);
        v_need := v_need - v_applied;
        v_used := v_used || jsonb_build_object(lot.id::text, v_native + coalesce((v_used ->> lot.id::text)::numeric,0));
        v_rows := v_rows || jsonb_build_array(jsonb_build_object(
          'receipt_id',lot.id,'number',lot.number,'account_id',lot.account_id,'account',lot.account,
          'method',lot.method,'currency',lot.currency,'amount',v_native::text,'target',v_target.currency,
          'covered',v_applied::text,'rounding',(v_exact-v_applied)::text,
          'rate',round(lot.numerator * 1.000000000000000000000000 / lot.denominator,16)::text,'rates',lot.rates,'rate_date',lot.received_on,'rate_source',lot.rate_source));
        exit when v_need <= 0;
      end loop;
      v_left := v_left || jsonb_build_object(v_target.currency,v_need::text);
    end loop;
  end loop;
  return jsonb_build_object('rows',v_rows,'shortfall',v_left,
    'sufficient',not exists (select 1 from jsonb_each_text(v_left) where value::numeric > 0));
end
$$;

create function private.pay_finance_voucher(p_id uuid, p_plan jsonb, p_methods text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
declare r public.requests;
declare v_plan jsonb;
declare v_on date;
declare item record;
declare target record;
declare v_offset uuid;
begin
  select * into v from public.finance_vouchers where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('finance.pay', v.center_id) then perform private.raise_error('forbidden'); end if;
  if v.request_id is not null then select * into r from public.requests where id = v.request_id for update; end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || v.center_id, 0));
  select * into v from public.finance_vouchers where id = p_id for update;
  if v.status in ('paid','awaiting_invoice') and p_plan is not null then return to_jsonb(v); end if;
  if v.status <> 'approved' or (r.id is not null and r.status <> 'in_execution') then
    perform private.raise_error('invalid_state');
  end if;
  v_on := private.finance_center_date(v.center_id);
  if p_plan is not null then
    perform private.finance_check_period(v.center_id, v_on);
    perform 1 from public.accounts a where a.id in (select account_id from public.finance_receipts
      where center_id = v.center_id and remaining > 0) order by a.id for update;
  end if;
  v_plan := private.finance_allocation(v.center_id,v.amounts,v_on) || jsonb_build_object('date',v_on);
  if p_plan is null then return v_plan; end if;
  if not (v_plan ->> 'sufficient')::boolean then
    perform private.raise_error('invalid_state', '{"reason":"insufficient_balance"}');
  end if;
  if p_plan <> v_plan then perform private.raise_error('conflict', '{"reason":"finance_plan_changed"}'); end if;
  if coalesce(cardinality(p_methods),0) not between 1 and 5 or array_position(p_methods,null) is not null
    or not p_methods <@ array['cash','bank','card','electronic','other'] then
    perform private.raise_error('validation_failed', '{"fields":["method"]}');
  end if;

  update public.finance_receipts f set remaining = f.remaining - t.used
  from (select (x ->> 'receipt_id')::uuid id, sum((x ->> 'amount')::numeric) used
    from jsonb_array_elements(v_plan -> 'rows') x group by 1) t where t.id = f.id;

  for item in select (x ->> 'account_id')::uuid account_id, x ->> 'currency' currency, sum((x ->> 'amount')::numeric) amount
    from jsonb_array_elements(v_plan -> 'rows') x group by 1,2 order by 1 loop
    perform private.insert_journal_entry(v_on,item.currency,'مصادر سند الصرف ' || v.number,
      jsonb_build_array(jsonb_build_object('account_id',private.finance_chart(v.center_id,item.currency,'1900'),'debit',item.amount),
        jsonb_build_object('account_id',item.account_id,'credit',item.amount)),null,null,'finance_voucher',v.id);
  end loop;
  for target in select key as currency, value::numeric as amount from jsonb_each_text(v.amounts) order by key loop
    v_offset := private.finance_chart(v.center_id,target.currency,case when v.kind = 'payroll' then '2100' else '5300' end);
    perform private.insert_journal_entry(v_on,target.currency,'سند صرف ' || v.number,
      jsonb_build_array(jsonb_build_object('account_id',v_offset,'debit',target.amount),
        jsonb_build_object('account_id',private.finance_chart(v.center_id,target.currency,'1900'),'credit',target.amount)),
      null,null,'finance_voucher',v.id);
  end loop;
  update public.finance_vouchers set status = case when r.id is null then 'paid' else 'awaiting_invoice' end,
    allocations = v_plan -> 'rows', methods = p_methods, paid_at = now(), paid_on = v_on, paid_by = auth.uid()
    where id = p_id returning * into v;
  return to_jsonb(v);
end
$$;

create function public.save_finance_expense(p_center uuid default null, p_title text default null,
  p_amount numeric default null, p_currency text default null, p_operation uuid default null, p_request uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.save_finance_expense(p_center,p_title,p_amount,p_currency,p_operation,p_request)
$$;
create function public.decide_finance_expense(p_id uuid,p_approve boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.decide_finance_expense(p_id,p_approve) $$;
create function public.pay_finance_voucher(p_id uuid,p_plan jsonb default null,p_methods text[] default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.pay_finance_voucher(p_id,p_plan,p_methods) $$;

revoke all on function private.finance_request_guard(), private.finance_legacy_expense_guard(),
  private.finance_allocation(uuid,jsonb,date) from public, anon, authenticated;
revoke all on function private.set_purchase_currency(uuid,text), public.set_purchase_currency(uuid,text),
  private.save_finance_expense(uuid,text,numeric,text,uuid,uuid), public.save_finance_expense(uuid,text,numeric,text,uuid,uuid),
  private.decide_finance_expense(uuid,boolean), public.decide_finance_expense(uuid,boolean),
  private.pay_finance_voucher(uuid,jsonb,text[]), public.pay_finance_voucher(uuid,jsonb,text[]) from public, anon;
grant execute on function private.set_purchase_currency(uuid,text), public.set_purchase_currency(uuid,text),
  private.save_finance_expense(uuid,text,numeric,text,uuid,uuid), public.save_finance_expense(uuid,text,numeric,text,uuid,uuid),
  private.decide_finance_expense(uuid,boolean), public.decide_finance_expense(uuid,boolean),
  private.pay_finance_voucher(uuid,jsonb,text[]), public.pay_finance_voucher(uuid,jsonb,text[]) to authenticated;

create function private.finance_invoice_allowed(p_request uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.current_user_active() and private.can_execute_request() and exists (
    select 1 from public.finance_vouchers v join public.requests r on r.id = v.request_id
    where r.id = p_request and r.status = 'in_execution' and v.status = 'awaiting_invoice'
      and auth.uid() = (select e.actor_id from public.request_events e where e.request_id = r.id
        and e.action = 'execution_started' order by e.created_at desc, e.id desc limit 1))
$$;
create function public.finance_invoice_allowed(p_request uuid) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.finance_invoice_allowed(p_request) $$;

-- Only the upload route can bind a file key to an invoice. Recheck the verified
-- user's permission under the request and voucher locks before finalizing.
create function private.store_finance_invoice(p_request uuid, p_actor uuid, p_aal text,
  p_key text, p_name text, p_size int, p_mime text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.request_attachments;
begin
  perform set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'aal',p_aal,'role','authenticated')::text,true);
  perform 1 from public.requests where id = p_request for update;
  if not private.finance_invoice_allowed(p_request) then perform private.raise_error('forbidden'); end if;
  insert into public.request_attachments (request_id,file_key,file_name,file_size,file_mime,uploaded_by)
    values (p_request,p_key,p_name,p_size,p_mime,p_actor) returning * into a;
  update public.finance_vouchers set status = 'paid', invoice_id = a.id,
    finalized_by = p_actor, finalized_at = now() where request_id = p_request;
  perform private.mark_request_fulfilled(p_request,'أُرفقت فاتورة الشراء');
  return to_jsonb(a);
end
$$;
revoke all on function private.finance_invoice_allowed(uuid), public.finance_invoice_allowed(uuid) from public, anon;
grant execute on function private.finance_invoice_allowed(uuid), public.finance_invoice_allowed(uuid) to authenticated;
create function public.store_finance_invoice(p_request uuid, p_actor uuid, p_aal text,
  p_key text, p_name text, p_size int, p_mime text) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.store_finance_invoice(p_request,p_actor,p_aal,p_key,p_name,p_size,p_mime)
$$;
revoke all on function private.store_finance_invoice(uuid,uuid,text,text,text,int,text),
  public.store_finance_invoice(uuid,uuid,text,text,text,int,text) from public, anon, authenticated;
grant execute on function private.store_finance_invoice(uuid,uuid,text,text,text,int,text),
  public.store_finance_invoice(uuid,uuid,text,text,text,int,text) to service_role;

create table public.finance_payroll (
  id uuid primary key default gen_random_uuid(),
  center_id uuid not null references public.centers,
  period date not null check (extract(day from period) = 1),
  status text not null default 'draft' check (status in ('draft','submitted','approved')),
  center_name text not null,
  rows jsonb not null default '[]',
  version int not null default 1,
  voucher_id uuid unique references public.finance_vouchers,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  edited_by uuid,
  submitted_by uuid,
  submitted_at timestamptz,
  decided_by uuid,
  decided_at timestamptz,
  unique (center_id, period)
);
create table public.finance_pay_settings (
  id uuid not null unique default gen_random_uuid(),
  center_id uuid not null references public.centers,
  line_id uuid not null references public.pay_lines,
  period date not null,
  amount numeric(14,2) not null,
  currency text not null,
  frequency text not null check (frequency in ('monthly','quarterly')),
  anchor date not null,
  circle_id uuid references public.circles,
  updated_by uuid not null,
  updated_at timestamptz not null default now(),
  primary key (line_id, period)
);
alter table public.finance_payroll enable row level security;
alter table public.finance_pay_settings enable row level security;
alter table public.finance_payroll force row level security;
alter table public.finance_pay_settings force row level security;
revoke all on public.finance_payroll, public.finance_pay_settings from anon, authenticated;
create trigger trg_audit after insert or update on public.finance_payroll for each row execute function private.audit_row();
create trigger trg_audit after insert or update on public.finance_pay_settings for each row execute function private.audit_row();

create function private.finance_payroll_approver(p_center uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.has_permission('payroll.approve',p_center)
    and exists (select 1 from public.user_global_roles where user_id = auth.uid() and role = 'general_supervisor')
$$;

create function private.finance_payroll_rows(p_center uuid,p_period date,p_edits jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare l record;
declare v_rows jsonb := '[]';
declare v_edit jsonb;
declare v_base numeric;
declare v_currency text;
declare v_freq text;
declare v_anchor date;
declare v_circle uuid;
declare v_circles jsonb;
declare v_circle_name text;
declare v_due boolean;
declare v_bonus numeric;
declare v_deduction numeric;
declare v_from date;
declare v_until date := (p_period + interval '1 month')::date;
declare v_present int;
declare v_absent int;
begin
  for l in
    select p.*, s.amount as saved_amount, s.currency as saved_currency, s.frequency as saved_frequency,
      s.anchor as saved_anchor, s.circle_id as saved_circle, s.period as settings_period,
      coalesce(f.full_name,p.payee_name) employee
    from public.pay_lines p left join public.profiles f on f.id = p.user_id
    left join lateral (select * from public.finance_pay_settings
      where line_id = p.id and period <= p_period order by period desc limit 1) s on true
    where p.center_id = p_center and p.active and p.start_month <= p_period
      and (p.frequency = 'monthly' or (p.frequency = 'every_n' and p.every_months = 3) or s.line_id is not null)
      and (private.finance_supported(p.currency) or s.line_id is not null)
    order by p.payee_name,p.id
  loop
    v_edit := p_edits -> l.id::text;
    v_base := coalesce((v_edit ->> 'base')::numeric,l.saved_amount,l.amount);
    v_currency := coalesce(v_edit ->> 'currency',l.saved_currency,l.currency);
    v_freq := coalesce(v_edit ->> 'frequency',l.saved_frequency,case when l.frequency = 'monthly' then 'monthly' else 'quarterly' end);
    v_anchor := coalesce(l.saved_anchor,l.start_month);
    if v_freq <> coalesce(l.saved_frequency,case when l.frequency = 'monthly' then 'monthly' else 'quarterly' end) then
      v_anchor := p_period;
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name) order by c.name,c.id),'[]') into v_circles
      from public.circles c where c.center_id = p_center and c.type = l.section
        and exists (select 1 from public.circle_teachers t where t.circle_id = c.id and t.user_id = l.user_id
          and t.valid_from < v_until and (t.valid_to is null or t.valid_to >= p_period));
    v_circle := case when v_edit ? 'circle_id' then nullif(v_edit ->> 'circle_id','')::uuid else l.saved_circle end;
    if v_circle is not null then
      select c.name into v_circle_name from public.circles c where c.id = v_circle and c.center_id = p_center and c.type = l.section;
      if not found or (v_edit ? 'circle_id' and v_circle is distinct from l.saved_circle and
        not exists (select 1 from jsonb_array_elements(v_circles) x where x ->> 'id' = v_circle::text)) then
        perform private.raise_error('validation_failed', '{"fields":["circle_id"]}');
      end if;
    else
      v_circle_name := null;
    end if;
    if v_base is null or not (v_base between 0 and 999999999999.99) or round(v_base,2) <> v_base
      or not private.finance_supported(v_currency) or v_freq not in ('monthly','quarterly') then
      perform private.raise_error('validation_failed', '{"fields":["amount","currency","frequency"]}');
    end if;
    v_due := private.pay_line_due(case when v_freq = 'monthly' then 'monthly' else 'every_n' end,
      3,v_anchor,extract(year from p_period)::int,extract(month from p_period)::int);
    v_from := case when v_freq = 'quarterly' and v_due then (p_period - interval '2 months')::date else p_period end;
    -- Read the existing attendance facts for this employee and center.
    select count(*) filter (where status = 'present'), count(*) filter (where status = 'absent')
      into v_present,v_absent from public.teacher_attendance
      where user_id = l.user_id and center_id = p_center and work_date >= v_from and work_date < v_until;
    v_bonus := coalesce((v_edit ->> 'bonus')::numeric,0);
    v_deduction := coalesce((v_edit ->> 'deduction')::numeric,0);
    if not (v_bonus between 0 and 999999999999.99 and v_deduction between 0 and 999999999999.99)
      or round(v_bonus,2) <> v_bonus or round(v_deduction,2) <> v_deduction
      or (not v_due and (v_bonus <> 0 or v_deduction <> 0))
      or v_base + v_bonus - v_deduction not between 0 and 999999999999.99 then
      perform private.raise_error('validation_failed', '{"fields":["amount"]}');
    end if;
    if v_edit is not null and (l.saved_amount is distinct from v_base or l.saved_currency is distinct from v_currency
      or l.saved_frequency is distinct from v_freq or l.saved_circle is distinct from v_circle) then
      insert into public.finance_pay_settings (center_id,line_id,period,amount,currency,frequency,anchor,circle_id,updated_by)
      values (p_center,l.id,p_period,v_base,v_currency,v_freq,v_anchor,v_circle,auth.uid())
      on conflict (line_id,period) do update set amount = excluded.amount,currency = excluded.currency,
        frequency = excluded.frequency,anchor = excluded.anchor,circle_id = excluded.circle_id,updated_by = excluded.updated_by,updated_at = now();
    end if;
    v_rows := v_rows || jsonb_build_array(jsonb_build_object(
      'line_id',l.id,'user_id',l.user_id,'employee',l.employee,'job',l.job,'section',l.section,'circle_id',v_circle,
      'circle',v_circle_name,'circles',v_circles,'frequency',v_freq,'currency',v_currency,'due',v_due,
      'from',v_from,'until',v_until,'base',v_base::text,'bonus',v_bonus::text,'deduction',v_deduction::text,
      'net',(case when v_due then v_base + v_bonus - v_deduction else 0 end)::text,
      'present',v_present,'absent',v_absent));
  end loop;
  return v_rows;
end
$$;

create function private.finance_payroll_totals(p_rows jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_object_agg(currency,total::text),'{}') from (
    select x ->> 'currency' currency, sum((x ->> 'net')::numeric) total
    from jsonb_array_elements(p_rows) x where (x ->> 'due')::boolean group by 1
  ) t where total > 0
$$;

create function private.finance_payroll_action(p_center uuid,p_period date,p_action text,p_version int,p_edits jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.finance_payroll;
declare v public.finance_vouchers;
declare t record;
declare v_actor uuid := auth.uid();
declare v_totals jsonb;
begin
  if p_center is null or p_period is null or extract(day from p_period) <> 1 or
    not (p_period between date '2000-01-01' and date '2199-12-01') then
    perform private.raise_error('validation_failed', '{"fields":["center","period"]}');
  end if;
  if p_action in ('approve','return') then
    if not private.finance_payroll_approver(p_center) then perform private.raise_error('forbidden'); end if;
  elsif not private.has_permission('payroll.prepare',p_center) then
    perform private.raise_error('forbidden');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || p_center,0));
  select * into b from public.finance_payroll where center_id = p_center and period = p_period for update;
  if not found and p_action = 'prepare' then
    insert into public.finance_payroll (center_id,period,center_name,rows,created_by)
      select id,p_period,name,private.finance_payroll_rows(id,p_period,'{}'),v_actor from public.centers where id = p_center and active
      returning * into b;
  end if;
  if b.id is null then perform private.raise_error('not_found'); end if;
  if p_action = 'prepare' or (p_action = 'approve' and b.status = 'approved') then return to_jsonb(b); end if;
  if b.version is distinct from p_version then perform private.raise_error('conflict', '{"reason":"finance_version_changed"}'); end if;

  if p_action = 'save' and b.status = 'draft' and jsonb_typeof(p_edits) = 'object' then
    update public.finance_payroll set rows = private.finance_payroll_rows(p_center,p_period,p_edits),
      edited_by = v_actor, version = version + 1 where id = b.id returning * into b;
  elsif p_action = 'submit' and b.status = 'draft' and private.finance_payroll_totals(b.rows) <> '{}' then
    update public.finance_payroll set status = 'submitted', submitted_by = v_actor, submitted_at = now(),
      version = version + 1 where id = b.id returning * into b;
  elsif p_action = 'return' and b.status = 'submitted' then
    update public.finance_payroll set status = 'draft', decided_by = v_actor, decided_at = now(),
      version = version + 1 where id = b.id returning * into b;
  elsif p_action = 'approve' and b.status = 'submitted' then
    if v_actor in (b.created_by,b.edited_by,b.submitted_by) then
      perform private.raise_error('forbidden', '{"reason":"sod_payroll_preparer"}');
    end if;
    perform pg_advisory_xact_lock(hashtextextended('finance-payroll-entitlements',0));
    if exists (
      select 1 from jsonb_array_elements(b.rows) a
      join public.finance_payroll f on f.center_id = p_center and f.status = 'approved'
      cross join lateral jsonb_array_elements(f.rows) z
      where (a ->> 'due')::boolean and (z ->> 'due')::boolean and a ->> 'line_id' = z ->> 'line_id'
        and daterange((a ->> 'from')::date,(a ->> 'until')::date) && daterange((z ->> 'from')::date,(z ->> 'until')::date)
    ) or exists (
      select 1 from jsonb_array_elements(b.rows) a
      join public.payroll_items i on i.line_id = (a ->> 'line_id')::uuid
        or (i.line_id is null and i.user_id = (a ->> 'user_id')::uuid and (i.center_id is null or i.center_id = p_center))
      join public.payroll_runs r on r.id = i.run_id and r.status in ('approved','paid')
      where (a ->> 'due')::boolean and make_date(r.year,r.month,1) >= (a ->> 'from')::date
        and make_date(r.year,r.month,1) < (a ->> 'until')::date
    ) then
      perform private.raise_error('duplicate', '{"reason":"finance_payroll_overlap"}');
    end if;
    perform private.finance_check_period(p_center,p_period);
    v_totals := private.finance_payroll_totals(b.rows);
    insert into public.finance_vouchers (center_id,title,kind,status,amounts,created_by,decided_by,decided_at)
    values (p_center,'كشف الرواتب ' || to_char(p_period,'YYYY-MM'),'payroll','approved',v_totals,b.created_by,v_actor,now())
      returning * into v;
    for t in select key currency,value::numeric amount from jsonb_each_text(v_totals) order by key loop
      perform private.insert_journal_entry(p_period,t.currency,'استحقاق كشف الرواتب ' || v.number,
        jsonb_build_array(jsonb_build_object('account_id',private.finance_chart(p_center,t.currency,'5100'),'debit',t.amount),
          jsonb_build_object('account_id',private.finance_chart(p_center,t.currency,'2100'),'credit',t.amount)),
        null,null,'finance_payroll',v.id);
    end loop;
    update public.finance_payroll set status = 'approved', voucher_id = v.id, decided_by = v_actor, decided_at = now(),
      version = version + 1 where id = b.id returning * into b;
  else
    perform private.raise_error('invalid_state');
  end if;
  return to_jsonb(b);
end
$$;

create function private.finance_legacy_payroll_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.status in ('approved','paid') and old.status = 'draft' then
    perform pg_advisory_xact_lock(hashtextextended('finance-payroll-entitlements',0));
    if exists (select 1 from public.payroll_items i join public.finance_payroll f
      on (i.center_id is null or f.center_id = i.center_id) and f.status = 'approved'
      cross join lateral jsonb_array_elements(f.rows) x
      where i.run_id = new.id and (x ->> 'line_id' = i.line_id::text
        or (i.line_id is null and x ->> 'user_id' = i.user_id::text)) and (x ->> 'due')::boolean
        and make_date(new.year,new.month,1) >= (x ->> 'from')::date
        and make_date(new.year,new.month,1) < (x ->> 'until')::date) then
      perform private.raise_error('duplicate', '{"reason":"finance_payroll_overlap"}');
    end if;
  end if;
  return new;
end
$$;
create trigger trg_finance_legacy_payroll_guard before update on public.payroll_runs
  for each row execute function private.finance_legacy_payroll_guard();

create function public.finance_payroll_action(p_center uuid,p_period date,p_action text,
  p_version int default null,p_edits jsonb default null) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.finance_payroll_action(p_center,p_period,p_action,p_version,p_edits)
$$;
revoke all on function private.finance_payroll_approver(uuid), private.finance_payroll_rows(uuid,date,jsonb),
  private.finance_payroll_totals(jsonb), private.finance_legacy_payroll_guard() from public, anon, authenticated;
revoke all on function private.finance_payroll_action(uuid,date,text,int,jsonb),
  public.finance_payroll_action(uuid,date,text,int,jsonb) from public, anon;
grant execute on function private.finance_payroll_action(uuid,date,text,int,jsonb),
  public.finance_payroll_action(uuid,date,text,int,jsonb) to authenticated;

create table public.finance_voucher_files (
  id uuid primary key default gen_random_uuid(),
  voucher_id uuid not null references public.finance_vouchers,
  center_id uuid not null references public.centers,
  file_key text not null unique,
  file_name text not null check (length(file_name) between 1 and 200),
  file_mime text not null check (file_mime in ('application/pdf','image/png','image/jpeg','image/webp')),
  file_size int not null check (file_size between 1 and 15728640),
  uploaded_by uuid not null,
  uploaded_at timestamptz not null default now()
);
create index finance_voucher_files_voucher on public.finance_voucher_files(voucher_id);
alter table public.finance_voucher_files enable row level security;
alter table public.finance_voucher_files force row level security;
revoke all on public.finance_voucher_files from anon, authenticated;
create trigger trg_audit after insert on public.finance_voucher_files for each row execute function private.audit_row();

create function private.finance_voucher_can_attach(p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.finance_vouchers v where v.id = p_id and v.kind = 'expense'
    and v.status <> 'rejected' and private.has_permission('finance.read',v.center_id)
    and (private.has_permission('finance.pay',v.center_id) or
      (v.created_by = auth.uid() and private.has_permission('expenses.create',v.center_id))))
$$;
create function public.finance_voucher_can_attach(p_id uuid) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.finance_voucher_can_attach(p_id) $$;

create function private.finance_voucher_store_file(p_id uuid,p_actor uuid,p_aal text,p_key text,p_name text,p_mime text,p_size int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
declare f public.finance_voucher_files;
begin
  perform set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'aal',p_aal,'role','authenticated')::text,true);
  select * into v from public.finance_vouchers where id = p_id for update;
  if not private.finance_voucher_can_attach(p_id) then perform private.raise_error('forbidden'); end if;
  if (select count(*) from public.finance_voucher_files where voucher_id = p_id) >= 10 then
    perform private.raise_error('validation_failed','{"reason":"too_many_attachments"}');
  end if;
  insert into public.finance_voucher_files(voucher_id,center_id,file_key,file_name,file_mime,file_size,uploaded_by)
  values (p_id,v.center_id,p_key,p_name,p_mime,p_size,p_actor) returning * into f;
  return jsonb_build_object('id',f.id,'name',f.file_name);
end
$$;
create function public.finance_voucher_store_file(p_id uuid,p_actor uuid,p_aal text,p_key text,p_name text,p_mime text,p_size int)
returns jsonb language sql security invoker set search_path = '' as $$
  select private.finance_voucher_store_file(p_id,p_actor,p_aal,p_key,p_name,p_mime,p_size)
$$;

create function private.finance_voucher_file(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare f public.finance_voucher_files;
begin
  select * into f from public.finance_voucher_files
    where id = p_id and private.has_permission('finance.read',center_id);
  if not found then return null; end if;
  perform audit.log('finance.voucher_file.view','finance_vouchers',f.voucher_id::text,f.center_id,null,
    jsonb_build_object('file_id',f.id));
  return jsonb_build_object('key',f.file_key,'name',f.file_name,'mime',f.file_mime);
end
$$;
create function public.finance_voucher_file(p_id uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.finance_voucher_file(p_id) $$;
revoke all on function private.finance_voucher_can_attach(uuid), public.finance_voucher_can_attach(uuid),
  private.finance_voucher_file(uuid), public.finance_voucher_file(uuid) from public, anon;
grant execute on function private.finance_voucher_can_attach(uuid), public.finance_voucher_can_attach(uuid),
  private.finance_voucher_file(uuid), public.finance_voucher_file(uuid) to authenticated;
revoke all on function private.finance_voucher_store_file(uuid,uuid,text,text,text,text,int),
  public.finance_voucher_store_file(uuid,uuid,text,text,text,text,int) from public, anon, authenticated;
grant execute on function private.finance_voucher_store_file(uuid,uuid,text,text,text,text,int),
  public.finance_voucher_store_file(uuid,uuid,text,text,text,text,int) to service_role;


create function private.finance_workflows(p_center uuid,p_from date,p_to date,p_currency text,p_status text,p_tab text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'centers', coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'today',private.finance_center_date(c.id),
      'can_record',private.has_permission('finance.post_entry',c.id),'can_manual',private.has_permission('fx.manage',c.id),
      'can_create',private.has_permission('expenses.create',c.id),'can_decide',private.has_permission('expenses.approve',c.id),
      'can_pay',private.has_permission('finance.pay',c.id),'can_prepare',private.has_permission('payroll.prepare',c.id),
      'can_approve',private.finance_payroll_approver(c.id)) order by c.name)
      from public.centers c where c.active and (private.has_permission('finance.read',c.id) or private.has_permission('payroll.read',c.id))), '[]'),
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'name',a.name,'currency',a.currency,'center_id',a.center_id) order by a.name)
      from public.accounts a where p_tab = 'revenue' and a.active and a.subtype in ('treasury','bank')
        and a.code !~ '^F-' and private.has_permission('finance.post_entry',a.center_id)), '[]'),
    'receipts', coalesce((select jsonb_agg(q order by q.received_on desc,q.number desc) from (
      select r.id,r.number,r.received_on,r.center_id,c.name center,r.amount::text,r.remaining::text,r.currency,r.method,
        a.name account,r.rates,r.rate_source,r.rate_reason,r.rate_at,u.full_name rate_user
      from public.finance_receipts r join public.centers c on c.id = r.center_id join public.accounts a on a.id = r.account_id
      left join public.profiles u on u.id = r.rate_by
      where p_tab = 'revenue' and private.has_permission('finance.read',r.center_id)
        and (p_center is null or r.center_id = p_center) and (p_from is null or r.received_on >= p_from)
        and (p_to is null or r.received_on <= p_to) and (p_currency is null or r.currency = p_currency)
        and (p_status is null or (p_status = 'missing' and r.rates is null) or (p_status = 'fixed' and r.rates is not null))
    ) q), '[]'),
    'balances', coalesce((select jsonb_agg(q order by q.center,q.currency,q.account,q.method) from (
      select r.center_id,c.name center,r.currency,a.name account,r.method,sum(r.remaining)::text amount,
        jsonb_agg(jsonb_build_object('id',r.id,'number',r.number,'amount',r.remaining::text,'date',r.received_on)
          order by r.received_on,r.number) lots
      from public.finance_receipts r join public.centers c on c.id = r.center_id join public.accounts a on a.id = r.account_id
      where p_tab = 'revenue' and r.remaining > 0 and a.active and private.has_permission('finance.read',r.center_id)
        and (p_center is null or r.center_id = p_center) and (p_currency is null or r.currency = p_currency)
      group by r.center_id,c.name,r.currency,a.id,a.name,r.method
    ) q), '[]'),
    'vouchers', coalesce((select jsonb_agg(q order by q.number desc) from (
      select v.id,v.number,v.title,v.center_id,c.name center,v.amounts,v.status,v.kind,v.methods,v.allocations,v.invoice_id,
        v.created_at,v.decided_at,v.paid_at,v.paid_on,v.finalized_at,
        creator.full_name creator, approver.full_name approver,payer.full_name payer, buyer.full_name buyer,
        r.id request_id,r.number request_number,b.id payroll_id,private.finance_voucher_can_attach(v.id) can_attach,
        coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'name',f.file_name) order by f.uploaded_at,f.id)
          from public.finance_voucher_files f where f.voucher_id = v.id),'[]') files
      from public.finance_vouchers v join public.centers c on c.id = v.center_id
      left join public.requests r on r.id = v.request_id left join public.finance_payroll b on b.voucher_id = v.id
      left join public.profiles creator on creator.id = v.created_by
      left join public.profiles approver on approver.id = v.decided_by
      left join public.profiles payer on payer.id = v.paid_by
      left join public.profiles buyer on buyer.id = v.finalized_by
      where p_tab = 'expenses' and private.has_permission('finance.read',v.center_id)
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

create function private.finance_payroll_document(p_id uuid,p_line uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b public.finance_payroll;
declare v public.finance_vouchers;
declare v_rows jsonb;
declare v_row jsonb;
begin
  select * into b from public.finance_payroll where id = p_id and status = 'approved';
  if not found then return null; end if;
  if p_line is null then
    if not private.has_permission('payroll.read',b.center_id) then return null; end if;
    select jsonb_agg(x) into v_rows from jsonb_array_elements(b.rows) x where (x ->> 'due')::boolean;
  else
    select x into v_row from jsonb_array_elements(b.rows) x where (x ->> 'line_id')::uuid = p_line and (x ->> 'due')::boolean;
    if not found or not (private.has_permission('payroll.read',b.center_id)
      or (coalesce((v_row ->> 'user_id')::uuid = auth.uid(),false) and private.current_user_active())) then
      return null;
    end if;
    select jsonb_agg(x) into v_rows from jsonb_array_elements(b.rows) x where (x ->> 'due')::boolean and
      ((x ->> 'line_id')::uuid = p_line or (x ->> 'user_id' is not null and x ->> 'user_id' = v_row ->> 'user_id'));
  end if;
  select * into v from public.finance_vouchers where id = b.voucher_id;
  perform audit.log('finance.payroll_document.view','finance_payroll',b.id::text,b.center_id,null,
    jsonb_build_object('line_id',p_line));
  return jsonb_build_object('period',b.period,'center',b.center_name,'approved_at',b.decided_at,
    'voucher',v.number,'rows',v_rows,'totals',private.finance_payroll_totals(v_rows));
end
$$;
create function public.finance_workflows(p_tab text,p_center uuid default null,p_from date default null,p_to date default null,
  p_currency text default null,p_status text default null) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select private.finance_workflows(p_center,p_from,p_to,p_currency,p_status,p_tab)
$$;
create function public.finance_payroll_document(p_id uuid,p_line uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.finance_payroll_document(p_id,p_line) $$;
revoke all on function private.finance_workflows(uuid,date,date,text,text,text), public.finance_workflows(text,uuid,date,date,text,text),
  private.finance_payroll_document(uuid,uuid), public.finance_payroll_document(uuid,uuid) from public, anon;
grant execute on function private.finance_workflows(uuid,date,date,text,text,text), public.finance_workflows(text,uuid,date,date,text,text),
  private.finance_payroll_document(uuid,uuid), public.finance_payroll_document(uuid,uuid) to authenticated;


drop function public.create_request(uuid,text,text,date,text,jsonb,boolean,uuid);
create function public.create_request(p_center uuid,p_title text,p_justification text default null,
  p_needed_by date default null,p_priority text default 'normal',p_items jsonb default null,
  p_submit boolean default true,p_type uuid default null,p_currency text default null,p_department text default null)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare v jsonb;
declare v_id uuid;
begin
  v := private.create_request(p_center,p_title,p_justification,p_needed_by,p_priority,p_items,false);
  v_id := (v ->> 'id')::uuid;
  if p_type is not null then perform private.set_request_type(v_id,p_type); end if;
  if p_department is not null then perform private.set_request_department(v_id,p_department); end if;
  if p_currency is not null then perform private.set_purchase_currency(v_id,p_currency); end if;
  if coalesce(p_submit,true) then
    return private.save_request(v_id,v ->> 'title',v ->> 'justification',(v ->> 'needed_by')::date,
      (select jsonb_agg(jsonb_build_object('name',i.name,'quantity',i.quantity,'unit',i.unit,'unit_price',i.unit_price,'note',i.note) order by i.position)
       from public.request_items i where i.request_id = v_id),true);
  end if;
  return private.request_json(v_id);
end
$$;
revoke all on function public.create_request(uuid,text,text,date,text,jsonb,boolean,uuid,text,text) from public, anon;
grant execute on function public.create_request(uuid,text,text,date,text,jsonb,boolean,uuid,text,text) to authenticated;

create function private.finance_start_purchase() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.finance_vouchers (center_id,title,kind,request_id,status,amounts,created_by,decided_by,decided_at)
  values (new.center_id,new.title,'purchase',new.id,'approved',
    jsonb_build_object(new.purchase_currency,new.approved_total::text),auth.uid(),new.decided_by,new.decided_at)
  on conflict (request_id) do nothing;
  return null;
end
$$;
create trigger trg_finance_start_purchase after update of status on public.requests for each row
  when (old.status = 'approved' and new.status = 'in_execution' and new.purchase_currency is not null)
  execute function private.finance_start_purchase();
revoke all on function private.finance_start_purchase() from public, anon, authenticated;

create function private.finance_request_status(p_request uuid) returns text
language sql stable security definer set search_path = '' as $$
  select v.status from public.finance_vouchers v join public.requests r on r.id = v.request_id
  where r.id = p_request and (private.can_see_request(r.center_id,r.requester_id) or private.dept_sees_request(r.department))
$$;
create function public.finance_request_status(p_request uuid) returns text
language sql stable security invoker set search_path = '' as $$ select private.finance_request_status(p_request) $$;
revoke all on function private.finance_request_status(uuid), public.finance_request_status(uuid) from public, anon;
grant execute on function private.finance_request_status(uuid), public.finance_request_status(uuid) to authenticated;

create function private.finance_my_payslips() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(s) order by s.period desc,s.center_name,s.employee),'[]') from (
    select distinct on (b.id) b.id,b.period,b.center_name,v.status,x ->> 'line_id' line_id,x ->> 'employee' employee
    from public.finance_payroll b join public.finance_vouchers v on v.id = b.voucher_id
    cross join lateral jsonb_array_elements(b.rows) x
    where b.status = 'approved' and (x ->> 'due')::boolean
      and x ->> 'user_id' = auth.uid()::text and private.current_user_active()
    order by b.id,x ->> 'line_id'
  ) s
$$;
create function public.finance_my_payslips() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.finance_my_payslips() $$;
revoke all on function private.finance_my_payslips(), public.finance_my_payslips() from public, anon;
grant execute on function private.finance_my_payslips(), public.finance_my_payslips() to authenticated;

create function private.finance_log_invoice_view(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
begin
  select f.* into v from public.finance_vouchers f join public.requests r on r.id = f.request_id
  where f.invoice_id = p_id and (private.can_see_request(r.center_id,r.requester_id) or private.dept_sees_request(r.department));
  if found then perform audit.log('finance.invoice.view','finance_vouchers',v.id::text,v.center_id); end if;
end
$$;
create function public.finance_log_invoice_view(p_id uuid) returns void
language sql security invoker set search_path = '' as $$ select private.finance_log_invoice_view(p_id) $$;
revoke all on function private.finance_log_invoice_view(uuid), public.finance_log_invoice_view(uuid) from public, anon;
grant execute on function private.finance_log_invoice_view(uuid), public.finance_log_invoice_view(uuid) to authenticated;
