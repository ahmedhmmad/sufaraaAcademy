-- Null owner means the academy. Existing receipts keep their owner and account.
alter table public.finance_receipts alter column center_id drop not null;

insert into public.accounts(code,name,type,subtype,currency)
select '4300-' || currency,'إيرادات الأكاديمية','income','general',currency
from unnest(array['ILS','USD','EGP','GBP','EUR']) currency
on conflict (code) do nothing;

create function private.finance_receipt_cashbox(p_center uuid,p_currency text,p_account uuid) returns uuid
language plpgsql set search_path = '' as $$
declare v_account uuid;
declare v_name text;
declare v_code text;
begin
  if p_account is null then
    select id into p_account from public.accounts
      where center_id is not distinct from p_center and currency=p_currency and active
        and type='asset' and subtype='treasury' and code !~ '^F-'
      order by (code = '1100-HQ-' || p_currency) desc,code limit 1;
    if p_account is null then
      if p_center is null then
        v_code := '1100-HQ-' || p_currency;
        v_name := 'خزينة الأكاديمية';
      else
        v_code := 'FC-' || p_currency || '-' || substr(md5(p_center::text),1,20);
        select left('خزينة ' || name,120) into v_name from public.centers where id=p_center and active;
        if not found then perform private.raise_error('not_found'); end if;
      end if;
      insert into public.accounts(code,name,type,subtype,currency,center_id)
      values (v_code,v_name,'asset','treasury',p_currency,p_center) on conflict (code) do nothing;
      select id into p_account from public.accounts where code=v_code;
    end if;
  end if;
  select id into v_account from public.accounts
    where id=p_account and active and type='asset' and subtype in ('treasury','bank') and currency=p_currency
      and center_id is not distinct from p_center and code !~ '^F-' for update;
  if not found then perform private.raise_error('validation_failed','{"reason":"finance_cashbox_owner"}'); end if;
  return v_account;
end
$$;
revoke all on function private.finance_receipt_cashbox(uuid,text,uuid) from public, anon, authenticated;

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

create or replace function private.record_finance_opening(p_center uuid,p_account uuid,p_currency text,p_amount numeric,
  p_on date,p_mode text,p_reference text,p_operation uuid,p_quote uuid,p_rates jsonb,p_source text,p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_actor uuid := auth.uid();
declare v_today date;
declare a public.accounts;
declare v public.finance_receipts;
declare v_income uuid;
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
      and center_id = p_center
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

create or replace function private.finance_workflows(p_center uuid,p_from date,p_to date,p_currency text,p_status text,p_tab text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'centers', coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'today',private.finance_center_date(c.id),
      'can_record',private.has_permission('finance.post_entry',c.id),'can_manual',private.has_permission('fx.manage',c.id),
      'can_create',private.has_permission('expenses.create',c.id),'can_decide',private.has_permission('expenses.approve',c.id),
      'can_pay',private.has_permission('finance.pay',c.id),'can_prepare',private.has_permission('payroll.prepare',c.id),
      'can_approve',private.finance_payroll_approver(c.id)) order by c.name)
      from public.centers c where c.active and (private.has_permission('finance.read',c.id) or private.has_permission('payroll.read',c.id))), '[]'),
    'academy', case when private.has_permission('finance.read',null) or private.has_permission('finance.post_entry',null) then
      jsonb_build_object('id','academy','name','الأكاديمية','today',private.finance_today(null),
        'can_record',private.has_permission('finance.post_entry',null),'can_manual',private.has_permission('fx.manage',null)) end,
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

create function private.create_finance_cashbox(p_center uuid,p_currency text) returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  if p_center is null or not private.has_permission('finance.post_entry',p_center) then
    perform private.raise_error('forbidden');
  end if;
  if not private.finance_supported(p_currency) then
    perform private.raise_error('validation_failed','{"fields":["currency"]}');
  end if;
  if not exists (select 1 from public.centers where id=p_center and active) then
    perform private.raise_error('not_found');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || p_center,0));
  return private.finance_receipt_cashbox(p_center,p_currency,null);
end
$$;
create function public.create_finance_cashbox(p_center uuid,p_currency text) returns uuid
language sql security invoker set search_path = '' as $$ select private.create_finance_cashbox(p_center,p_currency) $$;
revoke all on function private.create_finance_cashbox(uuid,text), public.create_finance_cashbox(uuid,text) from public, anon;
grant execute on function private.create_finance_cashbox(uuid,text), public.create_finance_cashbox(uuid,text) to authenticated;
