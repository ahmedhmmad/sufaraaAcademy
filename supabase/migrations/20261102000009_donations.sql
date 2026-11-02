-- المرحلة 9-4 (spec/27، D94): التبرعات والإيصالات. النقدي بقيد تلقائي، والعيني بقيمة تقديرية دون قيد. الرقم تسلسلي لكل سنة بلا فجوات.

create table public.donations (
  id uuid primary key default gen_random_uuid(),
  receipt_year smallint not null,
  receipt_seq int not null,
  receipt_no text not null unique,
  donor_name text check (char_length(donor_name) <= 160),
  donor_phone text check (char_length(donor_phone) <= 30),
  anonymous boolean not null default false,
  kind text not null check (kind in ('cash', 'in_kind')),
  amount numeric(15, 3) check (amount > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  in_kind_description text check (char_length(in_kind_description) <= 500),
  estimated_value numeric(15, 3) check (estimated_value >= 0),
  purpose text check (char_length(purpose) <= 300),
  center_id uuid references public.centers (id),
  treasury_id uuid references public.accounts (id),
  entry_id uuid references public.journal_entries (id),
  donation_date date not null,
  recorded_by uuid not null,
  created_at timestamptz not null default now(),
  unique (receipt_year, receipt_seq),
  check (anonymous or char_length(btrim(coalesce(donor_name, ''))) >= 2),
  check ((kind = 'cash' and amount is not null) or (kind = 'in_kind' and char_length(btrim(coalesce(in_kind_description, ''))) >= 2))
);
create trigger trg_audit after insert or update or delete on public.donations for each row execute function private.audit_row();
alter table public.donations enable row level security;
alter table public.donations force row level security;
revoke all on public.donations from anon, authenticated;

create function private.record_donation(p_kind text, p_donor text, p_phone text, p_anonymous boolean, p_amount numeric, p_currency text, p_treasury uuid,
  p_description text, p_estimated numeric, p_purpose text, p_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.donations;
  t public.accounts;
  v_income uuid;
  v_date date := coalesce(p_date, current_date);
  v_year smallint := extract(year from v_date)::smallint;
  v_seq int;
  v_cur text := upper(coalesce(p_currency, ''));
  e public.journal_entries;
begin
  if not private.has_permission('donations.record', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'donations.record')); end if;
  if p_kind = 'cash' then
    select * into t from public.accounts where id = p_treasury and active and subtype in ('treasury', 'bank');
    if not found then perform private.raise_error('not_found'); end if;
    v_cur := t.currency;
    select id into v_income from public.accounts where code = '4100-' || v_cur and active;
    if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'donation_account_missing')); end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('donations:' || v_year));
  select coalesce(max(receipt_seq), 0) + 1 into v_seq from public.donations where receipt_year = v_year;
  begin
    insert into public.donations (receipt_year, receipt_seq, receipt_no, donor_name, donor_phone, anonymous, kind, amount, currency, in_kind_description,
                                  estimated_value, purpose, center_id, treasury_id, donation_date, recorded_by)
    values (v_year, v_seq, 'DON-' || v_year || '-' || lpad(v_seq::text, 6, '0'), nullif(btrim(p_donor), ''), nullif(btrim(p_phone), ''), coalesce(p_anonymous, false),
            p_kind, case when p_kind = 'cash' then p_amount end, v_cur, nullif(btrim(p_description), ''), p_estimated, nullif(btrim(p_purpose), ''), t.center_id, t.id,
            v_date, (select auth.uid()))
    returning * into d;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('donor', 'amount', 'description', 'currency')));
  end;
  if p_kind = 'cash' then
    e := private.insert_journal_entry(v_date, v_cur, 'تبرع ' || d.receipt_no,
      jsonb_build_array(jsonb_build_object('account_id', t.id, 'debit', p_amount), jsonb_build_object('account_id', v_income, 'credit', p_amount)),
      null, null, 'donation', d.id);
    update public.donations set entry_id = e.id where id = d.id returning * into d;
  end if;
  return to_jsonb(d);
end
$$;

create function private.list_donations() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'receipt_no', d.receipt_no, 'donor', case when d.anonymous then 'فاعل خير' else d.donor_name end, 'kind', d.kind,
           'amount', d.amount, 'currency', d.currency, 'description', d.in_kind_description, 'estimated_value', d.estimated_value, 'purpose', d.purpose,
           'date', d.donation_date, 'treasury', a.name) order by d.created_at desc), '[]'::jsonb)
    from public.donations d left join public.accounts a on a.id = d.treasury_id
   where private.has_permission('donations.read', null)
$$;

revoke all on function private.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date), private.list_donations() from public, anon;
grant execute on function private.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date), private.list_donations() to authenticated;
create function public.record_donation(p_kind text, p_donor text, p_phone text, p_anonymous boolean, p_amount numeric, p_currency text, p_treasury uuid,
  p_description text, p_estimated numeric, p_purpose text, p_date date) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.record_donation(p_kind, p_donor, p_phone, p_anonymous, p_amount, p_currency, p_treasury, p_description, p_estimated, p_purpose, p_date) $$;
create function public.list_donations() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_donations() $$;
revoke all on function public.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date), public.list_donations() from public, anon;
grant execute on function public.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date), public.list_donations() to authenticated;
