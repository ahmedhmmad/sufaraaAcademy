-- المرحلة 9-1 (spec/27، D6، D7، D8، D26، D94): دليل الحسابات، والقيد المزدوج أحادي العملة، والخزائن وأرصدتها من القيود.
-- القيد لا يتغير ولا يُحذف بعد إدخاله (AC-9.2)، والتصحيح بقيد عكسي مرة واحدة (AC-9.3). الكتابة والقراءة عبر RPC حصراً.

create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (char_length(btrim(code)) between 2 and 30),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  type text not null check (type in ('asset', 'liability', 'income', 'expense', 'equity')),
  subtype text not null default 'general' check (subtype in ('treasury', 'bank', 'fx_clearing', 'payable_salaries', 'payable_rewards', 'advances', 'general')),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  center_id uuid references public.centers (id),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1
);
create index accounts_center_idx on public.accounts (center_id, updated_at);
create trigger trg_stamp before insert or update on public.accounts for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.accounts for each row execute function private.audit_row();

create table public.fiscal_periods (
  year smallint not null,
  month smallint not null check (month between 1 and 12),
  status text not null default 'open' check (status in ('open', 'closed')),
  country_code text not null,
  closed_by uuid,
  closed_at timestamptz,
  primary key (country_code, year, month)
);

create table public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  number bigint generated always as identity unique,
  entry_date date not null,
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  description text not null check (char_length(btrim(description)) between 2 and 500),
  source_type text,
  source_id uuid,
  reverses_id uuid unique references public.journal_entries (id),
  posted_by uuid not null,
  posted_at timestamptz not null default now(),
  client_op_id uuid
);
create unique index journal_entries_op on public.journal_entries (posted_by, client_op_id) where client_op_id is not null;
create index journal_entries_date_idx on public.journal_entries (entry_date desc);

create table public.journal_lines (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid not null references public.journal_entries (id),
  account_id uuid not null references public.accounts (id),
  debit numeric(15, 3) not null default 0 check (debit >= 0),
  credit numeric(15, 3) not null default 0 check (credit >= 0),
  memo text check (char_length(memo) <= 300),
  check ((debit = 0) <> (credit = 0))
);
create index journal_lines_entry_idx on public.journal_lines (entry_id);
create index journal_lines_account_idx on public.journal_lines (account_id);

create function private.journal_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_immutable'));
  return null;
end
$$;
create trigger trg_journal_immutable before update or delete on public.journal_entries for each row execute function private.journal_immutable();
create trigger trg_journal_immutable before update or delete on public.journal_lines for each row execute function private.journal_immutable();

-- التوازن وأحادية العملة عند نهاية المعاملة (AC-9.1)
create function private.journal_balanced() returns trigger
language plpgsql set search_path = ''
as $$
declare v_d numeric; v_c numeric; v_n int;
begin
  select coalesce(sum(l.debit), 0), coalesce(sum(l.credit), 0), count(*) filter (where a.currency <> e.currency)
    into v_d, v_c, v_n
    from public.journal_lines l join public.accounts a on a.id = l.account_id join public.journal_entries e on e.id = l.entry_id
   where l.entry_id = new.entry_id;
  if v_d <> v_c or v_d = 0 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_unbalanced')); end if;
  if v_n > 0 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_mixed_currency')); end if;
  return null;
end
$$;
create constraint trigger trg_journal_balanced after insert on public.journal_lines
  deferrable initially deferred for each row execute function private.journal_balanced();

alter table public.accounts enable row level security;
alter table public.accounts force row level security;
alter table public.fiscal_periods enable row level security;
alter table public.fiscal_periods force row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_entries force row level security;
alter table public.journal_lines enable row level security;
alter table public.journal_lines force row level security;
revoke all on public.accounts, public.fiscal_periods, public.journal_entries, public.journal_lines from anon, authenticated;

create function private.currency_decimals(p_currency text) returns int
language sql immutable set search_path = ''
as $$ select case when p_currency in ('KWD', 'BHD', 'JOD', 'OMR', 'TND') then 3 else 2 end $$;

-- الدليل الافتراضي لعملة مع خزينتها المركزية (D8)
create function private.seed_chart(p_currency text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c text := upper(btrim(p_currency));
begin
  if not private.has_permission('finance.post_entry', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.post_entry')); end if;
  if c !~ '^[A-Z]{3}$' then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('currency'))); end if;
  insert into public.accounts (code, name, type, subtype, currency)
  select r.code || '-' || c, r.name, r.type, r.subtype, c from (values
    ('1100-HQ', 'الخزينة المركزية', 'asset', 'treasury'),
    ('1200', 'سلف الموظفين', 'asset', 'advances'),
    ('1900', 'وسيط تحويل العملات', 'asset', 'fx_clearing'),
    ('2100', 'رواتب مستحقة', 'liability', 'payable_salaries'),
    ('2200', 'مكافآت مستحقة', 'liability', 'payable_rewards'),
    ('3000', 'رأس المال والأرصدة الافتتاحية', 'equity', 'general'),
    ('4100', 'التبرعات', 'income', 'general'),
    ('5100', 'الرواتب', 'expense', 'general'),
    ('5200', 'مكافآت الطلاب', 'expense', 'general'),
    ('5300', 'مصروفات تشغيلية', 'expense', 'general')
  ) r(code, name, type, subtype)
  on conflict (code) do nothing;
  return jsonb_build_object('currency', c);
end
$$;

-- خزينة اختيارية لمركز بعملته (D8)
create function private.create_center_treasury(p_center uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare ce public.centers; a public.accounts;
begin
  if not private.has_permission('finance.post_entry', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.post_entry')); end if;
  select * into ce from public.centers where id = p_center;
  if not found then perform private.raise_error('not_found'); end if;
  insert into public.accounts (code, name, type, subtype, currency, center_id)
  values ('1100-' || ce.currency || '-' || ce.code, 'خزينة ' || ce.name, 'asset', 'treasury', ce.currency, ce.id)
  on conflict (code) do update set active = true returning * into a;
  return to_jsonb(a);
end
$$;

-- النواة الداخلية للقيد؛ تستعملها مراحل المصروفات والرواتب أيضاً. p_lines: [{account_id, debit, credit, memo}]
create function private.insert_journal_entry(p_date date, p_currency text, p_description text, p_lines jsonb, p_op uuid, p_reverses uuid, p_source_type text, p_source_id uuid)
returns public.journal_entries
language plpgsql security definer set search_path = ''
as $$
declare
  e public.journal_entries;
  it jsonb;
  v_dec int := private.currency_decimals(p_currency);
  v_d numeric;
  v_c numeric;
begin
  if p_date is null or p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) < 2 or jsonb_array_length(p_lines) > 200 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('date', 'lines')));
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) x
               join public.accounts a on a.id = (x ->> 'account_id')::uuid
               join public.centers c on c.id = a.center_id
               join public.fiscal_periods f on f.country_code = c.country_code
              where f.status = 'closed' and f.year = extract(year from p_date) and f.month = extract(month from p_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'period_closed'));
  end if;
  begin
    insert into public.journal_entries (entry_date, currency, description, posted_by, client_op_id, reverses_id, source_type, source_id)
    values (p_date, upper(p_currency), btrim(p_description), (select auth.uid()), p_op, p_reverses, p_source_type, p_source_id) returning * into e;
    for it in select * from jsonb_array_elements(p_lines) loop
      v_d := coalesce(nullif(it ->> 'debit', '')::numeric, 0);
      v_c := coalesce(nullif(it ->> 'credit', '')::numeric, 0);
      if round(v_d, v_dec) <> v_d or round(v_c, v_dec) <> v_c then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('amount'), 'reason', 'amount_precision'));
      end if;
      if not exists (select 1 from public.accounts a where a.id = (it ->> 'account_id')::uuid and a.active) then
        perform private.raise_error('not_found');
      end if;
      insert into public.journal_lines (entry_id, account_id, debit, credit, memo)
      values (e.id, (it ->> 'account_id')::uuid, v_d, v_c, nullif(btrim(it ->> 'memo'), ''));
    end loop;
  exception when check_violation or invalid_text_representation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('description', 'currency', 'lines')));
  end;
  set constraints public.trg_journal_balanced immediate;
  return e;
end
$$;

create function private.post_journal_entry(p_date date, p_currency text, p_description text, p_lines jsonb, p_client_op_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare e public.journal_entries;
begin
  if not private.has_permission('finance.post_entry', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.post_entry')); end if;
  if p_client_op_id is not null then
    select * into e from public.journal_entries where posted_by = (select auth.uid()) and client_op_id = p_client_op_id;
    if found then return to_jsonb(e); end if;
  end if;
  return to_jsonb(private.insert_journal_entry(p_date, p_currency, p_description, p_lines, p_client_op_id, null, 'manual', null));
end
$$;

create function private.reverse_journal_entry(p_entry uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare o public.journal_entries; v_lines jsonb;
begin
  if not private.has_permission('finance.reverse', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.reverse')); end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'))); end if;
  select * into o from public.journal_entries where id = p_entry;
  if not found then perform private.raise_error('not_found'); end if;
  if o.reverses_id is not null or exists (select 1 from public.journal_entries x where x.reverses_id = o.id) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'entry_already_reversed'));
  end if;
  select jsonb_agg(jsonb_build_object('account_id', l.account_id, 'debit', l.credit, 'credit', l.debit)) into v_lines from public.journal_lines l where l.entry_id = o.id;
  begin
    return to_jsonb(private.insert_journal_entry(current_date, o.currency, 'عكس القيد ' || o.number || ': ' || btrim(p_reason), v_lines, null, o.id, 'reversal', o.id));
  exception when unique_violation then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'entry_already_reversed'));
  end;
end
$$;

-- القراءة: الحسابات بأرصدتها من القيود، وآخر القيود. مشرف المركز يرى خزينة مركزه فقط (AC-9.7)
create function private.finance_overview(p_limit int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_global boolean := private.has_permission('finance.read', null) and exists (
  select 1 from public.user_global_roles r where r.user_id = (select auth.uid()));
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return jsonb_build_object(
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'type', a.type, 'subtype', a.subtype,
          'currency', a.currency, 'center', ce.name, 'balance', coalesce(b.bal, 0)) order by a.currency, a.code)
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

revoke all on function private.journal_immutable(), private.journal_balanced(), private.currency_decimals(text),
  private.insert_journal_entry(date, text, text, jsonb, uuid, uuid, text, uuid) from public, anon, authenticated;
revoke all on function private.seed_chart(text), private.create_center_treasury(uuid), private.post_journal_entry(date, text, text, jsonb, uuid),
  private.reverse_journal_entry(uuid, text), private.finance_overview(int) from public, anon;
grant execute on function private.seed_chart(text), private.create_center_treasury(uuid), private.post_journal_entry(date, text, text, jsonb, uuid),
  private.reverse_journal_entry(uuid, text), private.finance_overview(int) to authenticated;

create function public.seed_chart(p_currency text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.seed_chart(p_currency) $$;
create function public.create_center_treasury(p_center uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.create_center_treasury(p_center) $$;
create function public.post_journal_entry(p_date date, p_currency text, p_description text, p_lines jsonb, p_client_op_id uuid default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.post_journal_entry(p_date, p_currency, p_description, p_lines, p_client_op_id) $$;
create function public.reverse_journal_entry(p_entry uuid, p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.reverse_journal_entry(p_entry, p_reason) $$;
create function public.finance_overview(p_limit int default 100) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.finance_overview(p_limit) $$;
revoke all on function public.seed_chart(text), public.create_center_treasury(uuid), public.post_journal_entry(date, text, text, jsonb, uuid),
  public.reverse_journal_entry(uuid, text), public.finance_overview(int) from public, anon;
grant execute on function public.seed_chart(text), public.create_center_treasury(uuid), public.post_journal_entry(date, text, text, jsonb, uuid),
  public.reverse_journal_entry(uuid, text), public.finance_overview(int) to authenticated;
