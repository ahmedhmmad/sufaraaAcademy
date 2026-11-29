-- Center ownership and the authority to spend from that center are independent.
alter table public.centers add column finance_disbursement_enabled boolean not null default false;
alter table public.finance_vouchers alter column center_id drop not null,
  add constraint finance_voucher_center_required check (kind = 'expense' or center_id is not null),
  add column paid_from_academy boolean not null default false;
alter table public.finance_voucher_files alter column center_id drop not null;
alter table public.finance_voucher_reversals alter column center_id drop not null,
  add column paid_from_academy boolean not null default false;

create function private.finance_funding_center(p_center uuid) returns uuid
language sql stable set search_path = '' as $$
  select id from public.centers where id=p_center and active and finance_disbursement_enabled
$$;

create function private.lock_finance_disbursement(p_center uuid) returns void
language plpgsql set search_path = '' as $$
begin
  -- Shared academy lots may be locked by vouchers belonging to different centers.
  perform pg_advisory_xact_lock(hashtextextended('finance-center:academy',0));
  if p_center is not null then
    perform pg_advisory_xact_lock(hashtextextended('finance-center:' || p_center,0));
  end if;
end
$$;

create function private.set_finance_center_disbursement(p_center uuid,p_enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_permission('centers.manage',null) or not private.has_permission('finance.pay',null) then
    perform private.raise_error('forbidden');
  end if;
  if p_center is null or p_enabled is null then perform private.raise_error('validation_failed'); end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || p_center,0));
  update public.centers set finance_disbursement_enabled=p_enabled
    where id=p_center and active;
  if not found then perform private.raise_error('not_found'); end if;
end
$$;
create function public.set_finance_center_disbursement(p_center uuid,p_enabled boolean) returns void
language sql security invoker set search_path = '' as $$
  select private.set_finance_center_disbursement(p_center,p_enabled)
$$;

-- Apply the freeze to legacy payouts, transfers and manual entries as well.
create function private.guard_center_treasury_disbursement() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_enabled boolean;
begin
  select c.active and c.finance_disbursement_enabled into v_enabled from public.accounts a
    join public.centers c on c.id=a.center_id
    where a.id=new.account_id and a.type='asset' and a.subtype in ('treasury','bank')
    for share of c;
  if found and not v_enabled then
    perform private.raise_error('invalid_state','{"reason":"finance_center_treasury_disabled"}');
  end if;
  return new;
end
$$;
create trigger trg_center_treasury_disbursement before insert on public.journal_lines
  for each row when (new.credit > 0) execute function private.guard_center_treasury_disbursement();

revoke all on function private.finance_funding_center(uuid), private.lock_finance_disbursement(uuid),
  private.guard_center_treasury_disbursement() from public, anon, authenticated;
revoke all on function private.set_finance_center_disbursement(uuid,boolean),
  public.set_finance_center_disbursement(uuid,boolean) from public, anon;
grant execute on function private.set_finance_center_disbursement(uuid,boolean),
  public.set_finance_center_disbursement(uuid,boolean) to authenticated;


create or replace function private.finance_chart(p_center uuid, p_currency text, p_code text) returns uuid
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
      when '5100' then 'الرواتب' when '5400' then 'مصروفات الأكاديمية' else 'مصروفات تشغيلية' end,
    case p_code when '4200' then 'income' when '2100' then 'liability'
      when '5100' then 'expense' when '5300' then 'expense' when '5400' then 'expense' else 'asset' end,
    case p_code when 'unassigned' then 'treasury' when '1900' then 'fx_clearing'
      when '2100' then 'payable_salaries' else 'general' end,
    p_currency, case when p_code = 'unassigned' then p_center end)
  on conflict (code) do nothing;
  select id into v_id from public.accounts where code = v_code and active;
  if v_id is null then perform private.raise_error('not_found'); end if;
  return v_id;
end
$$;

create or replace function private.save_finance_expense(p_center uuid, p_title text, p_amount numeric, p_currency text,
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
  if not private.has_permission('expenses.create', p_center) then perform private.raise_error('forbidden'); end if;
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
    select * into v from public.finance_vouchers where created_by = v_actor and operation = p_operation;
    if found then
      if v.center_id is distinct from p_center or v.kind <> 'expense' or v.title is distinct from btrim(p_title)
        or p_currency is null or p_amount is null or not (v.amounts ? p_currency)
        or (v.amounts ->> p_currency)::numeric is distinct from p_amount then
        perform private.raise_error('idempotency_key_reused');
      end if;
      return to_jsonb(v);
    end if;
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

create or replace function private.finance_allocation(p_center uuid, p_amounts jsonb, p_on date) returns jsonb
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
          where r.center_id is not distinct from p_center and a.center_id is not distinct from p_center
            and r.remaining > 0 and r.received_on <= p_on and a.active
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

create or replace function private.pay_finance_voucher_core(p_id uuid, p_plan jsonb, p_methods text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
declare r public.requests;
declare v_plan jsonb;
declare v_on date;
declare item record;
declare target record;
declare v_offset uuid;
declare v_source uuid;
begin
  select * into v from public.finance_vouchers where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if v.request_id is not null then select * into r from public.requests where id = v.request_id; end if;
  v_source := private.finance_funding_center(v.center_id);
  if v.status in ('paid','awaiting_invoice') and p_plan is not null then return to_jsonb(v); end if;
  if v.status <> 'approved' or (r.id is not null and r.status <> 'in_execution') then
    perform private.raise_error('invalid_state');
  end if;
  v_on := coalesce(private.finance_center_date(v.center_id),private.finance_today(null));
  if p_plan is not null then
    perform private.finance_check_period(v.center_id, v_on);
    perform 1 from public.accounts a where a.center_id is not distinct from v_source
      and a.id in (select account_id from public.finance_receipts
        where center_id is not distinct from v_source and remaining > 0)
      order by a.id for update;
  end if;
  v_plan := private.finance_allocation(v_source,v.amounts,v_on) || jsonb_build_object('date',v_on,
    'funding_scope',case when v_source is null then 'academy' else 'center' end);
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
    v_offset := private.finance_chart(v.center_id,target.currency,case when v.kind = 'payroll' then '2100' when v.center_id is null then '5400' else '5300' end);
    perform private.insert_journal_entry(v_on,target.currency,'سند صرف ' || v.number,
      jsonb_build_array(jsonb_build_object('account_id',v_offset,'debit',target.amount),
        jsonb_build_object('account_id',private.finance_chart(v.center_id,target.currency,'1900'),'credit',target.amount)),
      null,null,'finance_voucher',v.id);
  end loop;
  update public.finance_vouchers set status = case when r.id is null then 'paid' else 'awaiting_invoice' end,
    paid_from_academy = v_source is null, allocations = v_plan -> 'rows', methods = p_methods, paid_at = now(), paid_on = v_on, paid_by = auth.uid()
    where id = p_id returning * into v;
  return to_jsonb(v);
end
$$;

create or replace function private.pay_finance_voucher(p_id uuid,p_plan jsonb,p_methods text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
declare v_result jsonb;
begin
  select * into v from public.finance_vouchers where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('finance.pay',v.center_id) then perform private.raise_error('forbidden'); end if;
  if v.request_id is not null then perform 1 from public.requests where id = v.request_id for update; end if;
  perform private.lock_finance_disbursement(v.center_id);
  select * into v from public.finance_vouchers where id = p_id for update;
  if not private.has_permission('finance.pay',case
    when v.status in ('paid','awaiting_invoice') and not v.paid_from_academy then v.center_id
    when v.status in ('paid','awaiting_invoice') then null
    else private.finance_funding_center(v.center_id) end) then
    perform private.raise_error('forbidden');
  end if;
  if p_plan is null then
    return private.pay_finance_voucher_core(p_id,null,p_methods)
      || jsonb_build_object('payment_attempt',v.payment_attempt+1);
  end if;
  if p_plan->'payment_attempt' is distinct from to_jsonb(case
    when v.status in ('paid','awaiting_invoice') then v.payment_attempt else v.payment_attempt+1 end) then
    perform private.raise_error('conflict','{"reason":"finance_plan_changed"}');
  end if;
  v_result := private.pay_finance_voucher_core(p_id,p_plan-'payment_attempt',p_methods);
  if v.status <> 'approved' then return v_result; end if;
  update public.finance_vouchers set payment_attempt = payment_attempt+1 where id = p_id returning * into v;
  return to_jsonb(v);
end
$$;

create or replace function private.reverse_finance_voucher(p_id uuid,p_attempt int,p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
declare r public.requests;
declare x public.finance_voucher_reversals;
declare e public.journal_entries;
declare v_lines jsonb;
declare v_on date;
declare v_expected int;
declare v_entries uuid[];
begin
  select * into v from public.finance_vouchers where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('finance.reverse',v.center_id) then perform private.raise_error('forbidden'); end if;
  p_reason := btrim(coalesce(p_reason,''));
  if p_attempt is null or length(p_reason) not between 3 and 400 then
    perform private.raise_error('validation_failed','{"fields":["reason"]}');
  end if;

  if v.request_id is not null then select * into r from public.requests where id = v.request_id for update; end if;
  perform private.lock_finance_disbursement(v.center_id);
  select * into v from public.finance_vouchers where id = p_id for update;
  select * into x from public.finance_voucher_reversals where voucher_id = p_id and payment_attempt = p_attempt;
  if found then
    if x.paid_from_academy and not private.has_permission('finance.reverse',null) then
      perform private.raise_error('forbidden');
    end if;
    return to_jsonb(x);
  end if;
  if v.paid_from_academy and not private.has_permission('finance.reverse',null) then
    perform private.raise_error('forbidden');
  end if;
  if v.payment_attempt <> p_attempt or v.status not in ('paid','awaiting_invoice') then
    perform private.raise_error('invalid_state','{"reason":"finance_reverse_not_paid"}');
  end if;
  if r.id is not null and r.status not in ('in_execution','done','closed') then
    perform private.raise_error('invalid_state','{"reason":"finance_reverse_integrity"}');
  end if;

  v_on := coalesce(private.finance_center_date(v.center_id),private.finance_today(null));
  perform private.finance_check_period(v.center_id,v_on);
  -- Lock the original cashboxes before restoring lots or writing audit rows.
  perform 1 from public.accounts a where a.id in (
    select (j->>'account_id')::uuid from jsonb_array_elements(v.allocations) j)
    order by a.id for update;
  if v.allocations is null or jsonb_array_length(v.allocations)=0 or exists (
    select 1
    from jsonb_to_recordset(v.allocations) as j(receipt_id uuid,account_id uuid,currency text,amount numeric)
    left join public.finance_receipts f on f.id=j.receipt_id and f.center_id is not distinct from (case when v.paid_from_academy then null else v.center_id end)
      and f.account_id=j.account_id and f.currency=j.currency
    where f.id is null or j.amount is null or j.amount <= 0
  ) then
    perform private.raise_error('invalid_state','{"reason":"finance_reverse_integrity"}');
  end if;

  -- Each original funding account generated one journal entry, plus one entry
  -- for every payout currency. Older payments already carry the voucher source.
  select count(distinct j->>'account_id') into v_expected from jsonb_array_elements(v.allocations) j;
  select array_agg(j.id order by j.number) into v_entries from public.journal_entries j
  where j.source_type='finance_voucher' and j.source_id=v.id
    and not exists (select 1 from public.journal_entries rev where rev.reverses_id=j.id);
  if coalesce(cardinality(v_entries),0) <> v_expected + (select count(*) from jsonb_object_keys(v.amounts)) then
    perform private.raise_error('invalid_state','{"reason":"finance_reverse_integrity"}');
  end if;
  if exists (select 1 from (
    select j.receipt_id,sum(j.amount) amount
    from jsonb_to_recordset(v.allocations) as j(receipt_id uuid,amount numeric) group by j.receipt_id
  ) t join public.finance_receipts f on f.id=t.receipt_id where f.remaining+t.amount > f.amount) then
    perform private.raise_error('invalid_state','{"reason":"finance_reverse_integrity"}');
  end if;

  insert into public.finance_voucher_reversals(voucher_id,center_id,payment_attempt,reason,allocations,invoice_id,reversed_by,reversed_on,paid_from_academy)
  values (v.id,v.center_id,v.payment_attempt,p_reason,v.allocations,v.invoice_id,auth.uid(),v_on,v.paid_from_academy) returning * into x;
  for e in select * from public.journal_entries where id=any(v_entries) order by number loop
    select jsonb_agg(jsonb_build_object('account_id',l.account_id,'debit',l.credit,'credit',l.debit)
      order by l.account_id,l.id) into v_lines from public.journal_lines l where l.entry_id=e.id;
    perform private.insert_journal_entry(v_on,e.currency,'عكس قيد سند الصرف ' || e.number || ' · ' || p_reason,
      v_lines,null,e.id,'finance_voucher_reversal',x.id);
  end loop;
  update public.finance_receipts f set remaining=f.remaining+t.amount
  from (select j.receipt_id,sum(j.amount) amount
    from jsonb_to_recordset(v.allocations) as j(receipt_id uuid,amount numeric) group by j.receipt_id) t
  where f.id=t.receipt_id;
  update public.finance_vouchers set status='approved',allocations=null,methods=null,paid_at=null,paid_on=null,paid_by=null,
    invoice_id=null,finalized_at=null,finalized_by=null,paid_from_academy=false where id=p_id;

  if r.id is not null then
    if r.status <> 'in_execution' then
      perform private.request_flow_on();
      update public.requests set status='in_execution' where id=r.id;
    end if;
    insert into public.request_events(request_id,actor_id,action,note)
    values (r.id,auth.uid(),'payment_reversed','أعيدت الطلبية إلى التنفيذ بعد عكس الصرف');
  end if;
  return to_jsonb(x);
end
$$;

create or replace function private.finance_voucher_metadata(p_ids uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(v.id,jsonb_build_object(
    'payment_attempt',v.payment_attempt,
    'can_reverse',v.status in ('paid','awaiting_invoice') and private.has_permission('finance.reverse',v.center_id)
      and (not v.paid_from_academy or private.has_permission('finance.reverse',null)),
    'reversals',coalesce(h.rows,'[]'))),'{}')
  from public.finance_vouchers v
  left join lateral (
    select jsonb_agg(jsonb_build_object('id',x.id,'reason',x.reason,'reversed_at',x.reversed_at,
      'actor',p.full_name,'allocations',x.allocations,'invoice_id',x.invoice_id,
      'entries',coalesce((select jsonb_agg(jsonb_build_object('number',j.number,'currency',j.currency) order by j.number)
        from public.journal_entries j where j.source_type='finance_voucher_reversal' and j.source_id=x.id),'[]'))
      order by x.payment_attempt desc) rows
    from public.finance_voucher_reversals x left join public.profiles p on p.id=x.reversed_by
    where x.voucher_id=v.id
  ) h on true
  where v.id=any(p_ids) and private.has_permission('finance.read',v.center_id)
    and (v.kind <> 'payroll' or private.has_permission('payroll.read',v.center_id) or private.has_permission('finance.pay',v.center_id))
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
      where p_tab in ('revenue','academy-revenue') and private.has_permission('finance.read',r.center_id)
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

create or replace function public.finance_workflows(p_tab text,p_center uuid default null,p_from date default null,p_to date default null,
  p_currency text default null,p_status text default null) returns jsonb
language plpgsql stable security invoker set search_path = '' as $$
declare v_data jsonb := private.finance_workflows(p_center,p_from,p_to,p_currency,p_status,p_tab);
begin
  if p_tab not in ('expenses','academy-expenses') then return v_data; end if;
  return v_data || jsonb_build_object('voucher_metadata',private.finance_voucher_metadata(
    array(select (v->>'id')::uuid from jsonb_array_elements(v_data->'vouchers') v)));
end
$$;

create or replace function private.finance_overview(p_limit int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_global boolean := private.has_permission('finance.read', null) and exists (
  select 1 from public.user_global_roles r where r.user_id = (select auth.uid()));
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return jsonb_build_object(
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'type', a.type, 'subtype', a.subtype,
          'currency', a.currency, 'center', ce.name,
          'can_disburse', a.center_id is null or coalesce(ce.active and ce.finance_disbursement_enabled,false), 'balance', coalesce(b.bal, 0)) order by a.currency, a.code)
        from public.accounts a left join public.centers ce on ce.id = a.center_id
        left join lateral (select sum(l.debit - l.credit) bal from public.journal_lines l where l.account_id = a.id) b on true
       where a.active and (v_global or (a.center_id is not null and private.has_permission('finance.read', a.center_id)))), '[]'::jsonb),
    'entries', case when v_global then coalesce((select jsonb_agg(q order by q.number desc) from (
        select e.id, e.number, e.entry_date, e.currency, e.description, e.reverses_id, p.full_name posted_by,
               exists (select 1 from public.journal_entries x where x.reverses_id = e.id) reversed,
               (select sum(l.debit) from public.journal_lines l where l.entry_id = e.id) amount,
               (select jsonb_agg(jsonb_build_object('account', a.code || ' ' || a.name, 'debit', l.debit, 'credit', l.credit))
                  from public.journal_lines l join public.accounts a on a.id = l.account_id where l.entry_id = e.id) lines
          from public.journal_entries e left join public.profiles p on p.id = e.posted_by
         order by e.number desc limit least(greatest(coalesce(p_limit, 100), 1), 500)) q), '[]'::jsonb) else '[]'::jsonb end,
    'centers', case when v_global then coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'currency', c.currency) order by c.name) from public.centers c where c.active), '[]'::jsonb) else '[]'::jsonb end);
end
$$;
