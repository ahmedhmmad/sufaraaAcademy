-- Previously disbursed vouchers have attempt 0. Each subsequent payment gets a new
-- attempt, so an old confirmation cannot spend or reverse a corrected payment.
alter table public.finance_vouchers add column payment_attempt int not null default 0
  check (payment_attempt >= 0);

create table public.finance_voucher_reversals (
  id uuid primary key default gen_random_uuid(),
  voucher_id uuid not null references public.finance_vouchers,
  center_id uuid not null references public.centers,
  payment_attempt int not null,
  reason text not null check (length(btrim(reason)) between 3 and 400),
  allocations jsonb not null,
  invoice_id uuid references public.request_attachments,
  reversed_by uuid not null references public.profiles,
  reversed_at timestamptz not null default now(),
  reversed_on date not null,
  unique (voucher_id,payment_attempt)
);
alter table public.finance_voucher_reversals enable row level security;
alter table public.finance_voucher_reversals force row level security;
revoke all on public.finance_voucher_reversals from anon, authenticated;
create trigger trg_audit after insert on public.finance_voucher_reversals
  for each row execute function private.audit_row();

create index finance_voucher_payment_entries on public.journal_entries(source_id)
  where source_type = 'finance_voucher';
create index finance_voucher_reversal_entries on public.journal_entries(source_id)
  where source_type = 'finance_voucher_reversal';

alter table public.request_events drop constraint request_events_action_check,
  add constraint request_events_action_check check (action in (
    'created','submitted','edited','step_approved','returned','returned_to_step','resubmitted','approved','rejected',
    'execution_started','fulfilled','cancelled','payment_reversed'));

create or replace function private.finance_reverse_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.journal_entries e where e.id = new.reverses_id and
    (e.source_type in ('finance_receipt','finance_payroll','finance_opening')
     or (e.source_type = 'finance_voucher' and not (new.source_type is not distinct from 'finance_voucher_reversal'
       and exists (select 1 from public.finance_voucher_reversals x where x.id = new.source_id and x.voucher_id = e.source_id))))) then
    perform private.raise_error('invalid_state', '{"reason":"finance_linked_entry"}');
  end if;
  return new;
end
$$;

alter function private.pay_finance_voucher(uuid,jsonb,text[]) rename to pay_finance_voucher_core;
revoke all on function private.pay_finance_voucher_core(uuid,jsonb,text[]) from public, anon, authenticated;

create function private.pay_finance_voucher(p_id uuid,p_plan jsonb,p_methods text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
declare v_result jsonb;
begin
  select * into v from public.finance_vouchers where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('finance.pay',v.center_id) then perform private.raise_error('forbidden'); end if;
  if v.request_id is not null then perform 1 from public.requests where id = v.request_id for update; end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || v.center_id,0));
  select * into v from public.finance_vouchers where id = p_id for update;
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
create or replace function public.pay_finance_voucher(p_id uuid,p_plan jsonb default null,p_methods text[] default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.pay_finance_voucher(p_id,p_plan,p_methods) $$;
revoke all on function private.pay_finance_voucher(uuid,jsonb,text[]) from public, anon;
grant execute on function private.pay_finance_voucher(uuid,jsonb,text[]) to authenticated;

create function private.reverse_finance_voucher(p_id uuid,p_attempt int,p_reason text) returns jsonb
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
  perform pg_advisory_xact_lock(hashtextextended('finance-center:' || v.center_id,0));
  select * into v from public.finance_vouchers where id = p_id for update;
  select * into x from public.finance_voucher_reversals where voucher_id = p_id and payment_attempt = p_attempt;
  if found then return to_jsonb(x); end if;
  if v.payment_attempt <> p_attempt or v.status not in ('paid','awaiting_invoice') then
    perform private.raise_error('invalid_state','{"reason":"finance_reverse_not_paid"}');
  end if;
  if r.id is not null and r.status not in ('in_execution','done','closed') then
    perform private.raise_error('invalid_state','{"reason":"finance_reverse_integrity"}');
  end if;

  v_on := private.finance_center_date(v.center_id);
  perform private.finance_check_period(v.center_id,v_on);
  -- Lock the original cashboxes before restoring lots or writing audit rows.
  perform 1 from public.accounts a where a.id in (
    select (j->>'account_id')::uuid from jsonb_array_elements(v.allocations) j)
    order by a.id for update;
  if v.allocations is null or jsonb_array_length(v.allocations)=0 or exists (
    select 1
    from jsonb_to_recordset(v.allocations) as j(receipt_id uuid,account_id uuid,currency text,amount numeric)
    left join public.finance_receipts f on f.id=j.receipt_id and f.center_id=v.center_id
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

  insert into public.finance_voucher_reversals(voucher_id,center_id,payment_attempt,reason,allocations,invoice_id,reversed_by,reversed_on)
  values (v.id,v.center_id,v.payment_attempt,p_reason,v.allocations,v.invoice_id,auth.uid(),v_on) returning * into x;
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
    invoice_id=null,finalized_at=null,finalized_by=null where id=p_id;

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
create function public.reverse_finance_voucher(p_id uuid,p_attempt int,p_reason text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.reverse_finance_voucher(p_id,p_attempt,p_reason) $$;
revoke all on function private.reverse_finance_voucher(uuid,int,text), public.reverse_finance_voucher(uuid,int,text) from public, anon;
grant execute on function private.reverse_finance_voucher(uuid,int,text), public.reverse_finance_voucher(uuid,int,text) to authenticated;

create function private.finance_voucher_metadata(p_ids uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(v.id,jsonb_build_object(
    'payment_attempt',v.payment_attempt,
    'can_reverse',v.status in ('paid','awaiting_invoice') and private.has_permission('finance.reverse',v.center_id),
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
revoke all on function private.finance_voucher_metadata(uuid[]) from public, anon;
grant execute on function private.finance_voucher_metadata(uuid[]) to authenticated;

create or replace function public.finance_workflows(p_tab text,p_center uuid default null,p_from date default null,p_to date default null,
  p_currency text default null,p_status text default null) returns jsonb
language plpgsql stable security invoker set search_path = '' as $$
declare v_data jsonb := private.finance_workflows(p_center,p_from,p_to,p_currency,p_status,p_tab);
begin
  if p_tab <> 'expenses' then return v_data; end if;
  return v_data || jsonb_build_object('voucher_metadata',private.finance_voucher_metadata(
    array(select (v->>'id')::uuid from jsonb_array_elements(v_data->'vouchers') v)));
end
$$;
create function private.finance_invoice_attempt(p_request uuid) returns int
language sql stable security definer set search_path = '' as $$
  select payment_attempt from public.finance_vouchers
    where request_id=p_request and private.finance_invoice_allowed(p_request)
$$;
create function public.finance_invoice_attempt(p_request uuid) returns int
language sql stable security invoker set search_path = '' as $$ select private.finance_invoice_attempt(p_request) $$;
revoke all on function private.finance_invoice_attempt(uuid), public.finance_invoice_attempt(uuid) from public, anon;
grant execute on function private.finance_invoice_attempt(uuid), public.finance_invoice_attempt(uuid) to authenticated;

create function private.store_finance_invoice_for_payment(p_request uuid,p_attempt int,p_actor uuid,p_aal text,
  p_key text,p_name text,p_size int,p_mime text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.requests where id=p_request for update;
  if p_attempt is null or not exists (select 1 from public.finance_vouchers
    where request_id=p_request and payment_attempt=p_attempt and status='awaiting_invoice') then
    perform private.raise_error('conflict','{"reason":"finance_invoice_payment_changed"}');
  end if;
  return private.store_finance_invoice(p_request,p_actor,p_aal,p_key,p_name,p_size,p_mime);
end
$$;
create function public.store_finance_invoice_for_payment(p_request uuid,p_attempt int,p_actor uuid,p_aal text,
  p_key text,p_name text,p_size int,p_mime text) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.store_finance_invoice_for_payment(p_request,p_attempt,p_actor,p_aal,p_key,p_name,p_size,p_mime)
$$;
revoke all on function private.store_finance_invoice_for_payment(uuid,int,uuid,text,text,text,int,text),
  public.store_finance_invoice_for_payment(uuid,int,uuid,text,text,text,int,text) from public, anon, authenticated;
grant execute on function private.store_finance_invoice_for_payment(uuid,int,uuid,text,text,text,int,text),
  public.store_finance_invoice_for_payment(uuid,int,uuid,text,text,text,int,text) to service_role;

create or replace function private.finance_log_invoice_view(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.finance_vouchers;
begin
  select f.* into v from public.finance_vouchers f join public.requests r on r.id=f.request_id
  where (f.invoice_id=p_id or exists (select 1 from public.finance_voucher_reversals x where x.voucher_id=f.id and x.invoice_id=p_id))
    and (private.can_see_request(r.center_id,r.requester_id) or private.dept_sees_request(r.department));
  if found then perform audit.log('finance.invoice.view','finance_vouchers',v.id::text,v.center_id); end if;
end
$$;
