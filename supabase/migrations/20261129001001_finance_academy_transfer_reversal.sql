create table public.finance_academy_transfer_reversals (
  id uuid primary key default gen_random_uuid(),
  transfer_id uuid not null unique references public.finance_academy_transfers,
  reason text not null check (length(btrim(reason)) between 3 and 400),
  reversed_by uuid not null references public.profiles,
  reversed_at timestamptz not null default now(),
  reversed_on date not null
);
alter table public.finance_academy_transfer_reversals enable row level security;
alter table public.finance_academy_transfer_reversals force row level security;
revoke all on public.finance_academy_transfer_reversals from anon,authenticated;
create trigger trg_audit after insert on public.finance_academy_transfer_reversals
  for each row execute function private.audit_row();

create or replace function private.finance_reverse_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from public.journal_entries e where e.id = new.reverses_id and
    (e.source_type in ('finance_receipt','finance_payroll','finance_opening','finance_academy_transfer_reversal')
     or (e.source_type = 'finance_voucher' and not (new.source_type is not distinct from 'finance_voucher_reversal'
       and exists (select 1 from public.finance_voucher_reversals x where x.id = new.source_id and x.voucher_id = e.source_id)))
     or (e.source_type = 'finance_academy_transfer' and not (new.source_type is not distinct from 'finance_academy_transfer_reversal'
       and exists (select 1 from public.finance_academy_transfer_reversals x where x.id = new.source_id and x.transfer_id = e.source_id))))) then
    perform private.raise_error('invalid_state','{"reason":"finance_linked_entry"}');
  end if;
  return new;
end
$$;

create function private.reverse_finance_academy_transfer(p_id uuid,p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_transfer public.finance_academy_transfers;
declare v_reversal public.finance_academy_transfer_reversals;
declare v_destination public.finance_receipts;
declare v_on date := private.finance_today(null);
declare v_entries uuid[];
declare v_entry public.journal_entries;
declare v_lines jsonb;
begin
  if not private.has_permission('finance.reverse',null) then perform private.raise_error('forbidden'); end if;
  p_reason := btrim(coalesce(p_reason,''));
  if length(p_reason) not between 3 and 400 then
    perform private.raise_error('validation_failed','{"fields":["reason"]}');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance-center:academy',0));
  select * into v_transfer from public.finance_academy_transfers where id=p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  select * into v_reversal from public.finance_academy_transfer_reversals where transfer_id=p_id;
  if found then return to_jsonb(v_reversal); end if;

  perform 1 from public.accounts where id in (v_transfer.source_account_id,v_transfer.destination_account_id)
    order by id for update;
  select * into v_destination from public.finance_receipts where id=v_transfer.destination_receipt_id for update;
  if v_destination.id is null or v_destination.center_id is not null or v_destination.method<>'transfer'
    or v_destination.account_id<>v_transfer.destination_account_id or v_destination.currency<>v_transfer.destination_currency
    or v_destination.amount<>v_transfer.destination_amount then
    perform private.raise_error('invalid_state','{"reason":"finance_transfer_reverse_integrity"}');
  end if;
  if v_destination.remaining<>v_destination.amount then
    perform private.raise_error('invalid_state','{"reason":"finance_transfer_reverse_in_use"}');
  end if;
  if exists (
    select 1 from (select receipt_id,sum(amount) as restored,count(*) as uses
      from jsonb_to_recordset(v_transfer.source_lots) as j(receipt_id uuid,amount numeric) group by receipt_id) j
    left join public.finance_receipts r on r.id=j.receipt_id and r.center_id is null
      and r.account_id=v_transfer.source_account_id and r.currency=v_transfer.source_currency
    where r.id is null or j.uses<>1 or j.restored is null or j.restored<=0 or r.remaining+j.restored>r.amount
  ) then
    perform private.raise_error('invalid_state','{"reason":"finance_transfer_reverse_integrity"}');
  end if;

  select array_agg(e.id order by e.number) into v_entries from public.journal_entries e
  where e.source_type='finance_academy_transfer' and e.source_id=p_id
    and not exists (select 1 from public.journal_entries rev where rev.reverses_id=e.id);
  if coalesce(cardinality(v_entries),0) <> (case when v_transfer.source_currency=v_transfer.destination_currency then 1 else 2 end)
    or not coalesce(v_destination.entry_id=any(v_entries),false) then
    perform private.raise_error('invalid_state','{"reason":"finance_transfer_reverse_integrity"}');
  end if;

  insert into public.finance_academy_transfer_reversals(transfer_id,reason,reversed_by,reversed_on)
    values (p_id,p_reason,auth.uid(),v_on) returning * into v_reversal;
  -- Retire the incoming lot and restore only the originally reserved funds.
  -- Any originally unallocated cash returns through the ledger as unallocated cash.
  update public.finance_receipts set remaining=0 where id=v_destination.id;
  update public.finance_receipts r set remaining=r.remaining+j.amount
    from jsonb_to_recordset(v_transfer.source_lots) as j(receipt_id uuid,amount numeric)
    where r.id=j.receipt_id;

  for v_entry in select * from public.journal_entries where id=any(v_entries) order by number loop
    select jsonb_agg(jsonb_build_object('account_id',l.account_id,'debit',l.credit,'credit',l.debit)
      order by l.account_id,l.id) into v_lines from public.journal_lines l where l.entry_id=v_entry.id;
    perform private.insert_journal_entry(v_on,v_entry.currency,'عكس تحويل خزينة الأكاديمية ' || v_transfer.number || ' · ' || p_reason,
      v_lines,null,v_entry.id,'finance_academy_transfer_reversal',v_reversal.id);
  end loop;
  return to_jsonb(v_reversal);
end
$$;

create function public.reverse_finance_academy_transfer(p_id uuid,p_reason text) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.reverse_finance_academy_transfer(p_id,p_reason)
$$;
revoke all on function private.reverse_finance_academy_transfer(uuid,text),
  public.reverse_finance_academy_transfer(uuid,text) from public,anon;
grant execute on function private.reverse_finance_academy_transfer(uuid,text),
  public.reverse_finance_academy_transfer(uuid,text) to authenticated;

create or replace function private.finance_academy_transfer_data() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.has_permission('finance.read',null) then perform private.raise_error('forbidden'); end if;
  return jsonb_build_object(
    'today',private.finance_today(null),
    'can_record',private.has_permission('finance.post_entry',null),
    'can_manual',private.has_permission('fx.manage',null),
    'can_reverse',private.has_permission('finance.reverse',null),
    'accounts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'currency',currency) order by currency,name)
      from public.accounts where active and center_id is null and type='asset' and subtype in ('treasury','bank')
        and code !~ '^F-' and private.finance_supported(currency)),'[]'),
    'transfers',coalesce((select jsonb_agg(jsonb_build_object(
      'id',t.id,'number',t.number,'date',t.transfer_date,'source',f.name,'destination',d.name,
      'source_currency',t.source_currency,'destination_currency',t.destination_currency,
      'source_amount',t.source_amount::text,'destination_amount',t.destination_amount::text,'rate',t.rate::text,
      'rate_source',t.rate_source,'reference',t.reference,'receipt_id',r.id,'rates_fixed',r.rates is not null,
      'destination_intact',r.remaining=t.destination_amount,
      'reversal',case when x.id is not null then jsonb_build_object(
        'reason',x.reason,'date',x.reversed_on,'actor',p.full_name,
        'entries',coalesce((select jsonb_agg(jsonb_build_object('number',e.number,'currency',e.currency) order by e.number)
          from public.journal_entries e where e.source_type='finance_academy_transfer_reversal' and e.source_id=x.id),'[]')) end
    ) order by t.transfer_date desc,t.number desc)
      from public.finance_academy_transfers t join public.accounts f on f.id=t.source_account_id
      join public.accounts d on d.id=t.destination_account_id join public.finance_receipts r on r.id=t.destination_receipt_id
      left join public.finance_academy_transfer_reversals x on x.transfer_id=t.id
      left join public.profiles p on p.id=x.reversed_by),'[]'));
end
$$;

create index finance_academy_transfer_reversal_entries on public.journal_entries(source_id)
  where source_type='finance_academy_transfer_reversal';
